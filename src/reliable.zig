const std = @import("std");
const Io = std.Io;
const net = std.Io.net;

const magic: u8 = 0x5A;
const header_len = 6; // magic(1) + type(1) + seq(4)
const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(300), .clock = .awake } };
const max_retries: u32 = 20;

const PacketType = enum(u8) { data = 0, ack = 1 };

const Packet = struct {
    type: PacketType,
    seq: u32,
    /// Для принятых пакетов `payload` указывает ВНУТРЬ буфера декодирования —
    /// валиден ровно столько, сколько жив тот буфер (zero-copy).
    payload: []const u8 = &.{},

    fn encode(self: Packet, buf: []u8) []u8 {
        std.debug.assert(buf.len >= header_len + self.payload.len);
        buf[0] = magic;
        buf[1] = @intFromEnum(self.type);
        std.mem.writeInt(u32, buf[2..6], self.seq, .little);
        @memcpy(buf[header_len..][0..self.payload.len], self.payload);
        return buf[0 .. header_len + self.payload.len];
    }

    fn decode(bytes: []const u8) !Packet {
        if (bytes.len < header_len) return error.TooShort;
        if (bytes[0] != magic) return error.BadMagic;
        const t: PacketType = switch (bytes[1]) {
            0 => .data,
            1 => .ack,
            else => return error.BadType,
        };
        return .{ .type = t, .seq = std.mem.readInt(u32, bytes[2..6], .little), .payload = bytes[header_len..] };
    }
};

/// Одна сторона надёжного канала поверх UDP: собирает сокет, io, симулятор
/// потерь и состояние, чтобы вызовы читались как `ep.method(...)`.
const Endpoint = struct {
    sock: net.Socket,
    io: Io,
    rng: std.Random,
    loss: f32,
    last_delivered: ?u32 = null,

    fn bind(io: Io, port: u16, rng: std.Random, loss: f32) !Endpoint {
        const addr = try net.IpAddress.parseIp4("127.0.0.1", port);
        return .{ .sock = try addr.bind(io, .{ .mode = .dgram }), .io = io, .rng = rng, .loss = loss };
    }

    fn close(e: *Endpoint) void {
        e.sock.close(e.io);
    }

    // Единственная точка, где «теряются» пакеты (DATA или ACK).
    fn maybeSend(e: *Endpoint, dest: *const net.IpAddress, bytes: []const u8) !void {
        if (e.rng.float(f32) < e.loss) {
            std.debug.print("  [drop] {d} bytes\n", .{bytes.len});
            return;
        }
        try e.sock.send(e.io, dest, bytes);
    }

    fn awaitAck(e: *Endpoint, want_seq: u32) !bool {
        var buf: [64]u8 = undefined;
        const msg = e.sock.receiveTimeout(e.io, &buf, timeout) catch |err| switch (err) {
            error.Timeout => return false,
            else => return err,
        };
        const pkt = Packet.decode(msg.data) catch return false;
        return pkt.type == .ack and pkt.seq == want_seq;
    }

    fn sendReliable(e: *Endpoint, peer: net.IpAddress, seq: u32, payload: []const u8) !void {
        var sbuf: [2048]u8 = undefined;
        const wire = (Packet{ .type = .data, .seq = seq, .payload = payload }).encode(&sbuf);
        var attempt: u32 = 0;
        while (attempt < max_retries) : (attempt += 1) {
            try e.maybeSend(&peer, wire);
            if (try e.awaitAck(seq)) return;
            std.debug.print("  seq {d}: timeout, retransmit #{d}\n", .{ seq, attempt + 1 });
        }
        return error.PeerUnreachable;
    }

    /// Чистая логика дедупа: в stop-and-wait seq строго растут, поэтому всё
    /// <= уже доставленного — повтор. Без side-effect'ов → тестируется отдельно.
    fn isDuplicate(last_delivered: ?u32, seq: u32) bool {
        return if (last_delivered) |ld| seq <= ld else false;
    }

    fn runSender(e: *Endpoint, peer: net.IpAddress) !void {
        const msgs = [_][]const u8{ "hello", "this is", "a reliable", "udp channel" };
        for (msgs, 0..) |m, i| {
            try e.sendReliable(peer, @intCast(i), m);
            std.debug.print("ok seq {d}: {s}\n", .{ i, m });
        }
    }

    fn runReceiver(e: *Endpoint) !void {
        var rbuf: [2048]u8 = undefined;
        std.debug.print("listening...\n", .{});
        while (true) {
            const msg = try e.sock.receive(e.io, &rbuf);
            const pkt = Packet.decode(msg.data) catch continue;
            if (pkt.type != .data) continue;
            // ACK шлём ВСЕГДА (дубликат прилетел из-за потери прошлого ACK).
            var abuf: [header_len]u8 = undefined;
            try e.maybeSend(&msg.from, (Packet{ .type = .ack, .seq = pkt.seq }).encode(&abuf));
            if (isDuplicate(e.last_delivered, pkt.seq)) {
                std.debug.print("  (dup seq {d}, re-acked)\n", .{pkt.seq});
                continue;
            }
            e.last_delivered = pkt.seq;
            std.debug.print("deliver seq {d}: {s}\n", .{ pkt.seq, pkt.payload });
        }
    }
};

const Role = enum { send, recv };

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    if (argv.len < 4) return error.Usage;
    const role = std.meta.stringToEnum(Role, argv[1]) orelse return error.Usage;
    const my_port = try std.fmt.parseInt(u16, argv[2], 10);
    const peer_port = try std.fmt.parseInt(u16, argv[3], 10);
    const loss = if (argv.len >= 5) try std.fmt.parseFloat(f32, argv[4]) else 0.0;

    var prng = std.Random.DefaultPrng.init(my_port);
    var ep = try Endpoint.bind(io, my_port, prng.random(), loss);
    defer ep.close();

    switch (role) {
        .send => try ep.runSender(try net.IpAddress.parseIp4("127.0.0.1", peer_port)),
        .recv => try ep.runReceiver(),
    }
}

test "packet round-trip" {
    var buf: [64]u8 = undefined;
    const wire = (Packet{ .type = .data, .seq = 42, .payload = "hi" }).encode(&buf);
    const got = try Packet.decode(wire);
    try std.testing.expectEqual(PacketType.data, got.type);
    try std.testing.expectEqual(@as(u32, 42), got.seq);
    try std.testing.expectEqualStrings("hi", got.payload);
}

test "decode rejects bad input" {
    try std.testing.expectError(error.TooShort, Packet.decode("abc"));
    try std.testing.expectError(error.BadMagic, Packet.decode(&[_]u8{ 0, 0, 0, 0, 0, 0 }));
}

test "dedup is monotonic" {
    try std.testing.expect(!Endpoint.isDuplicate(null, 0)); // первый пакет — новый
    try std.testing.expect(Endpoint.isDuplicate(0, 0)); // тот же seq — дубль
    try std.testing.expect(Endpoint.isDuplicate(2, 1)); // старее — дубль
    try std.testing.expect(!Endpoint.isDuplicate(2, 3)); // новее — новый
}

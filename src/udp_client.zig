const std = @import("std");
const net = std.Io.net;

const PORT = 12345;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const server = try net.IpAddress.parseIp4("127.0.0.1", PORT);
    const me = try net.IpAddress.parseIp4("127.0.0.1", 0); // эфемерный порт
    var sock = try me.bind(io, .{ .mode = .dgram });
    defer sock.close(io);

    var buf: [256]u8 = undefined;
    var i: u32 = 0;
    while (i < 5) : (i += 1) {
        var out: [256]u8 = undefined;
        const req = try std.fmt.bufPrint(&out, "hello {d}", .{i});
        try sock.send(io, &server, req);
        std.debug.print("client -> \"{s}\"\n", .{req});
        const msg = try sock.receive(io, &buf);
        std.debug.print("client <- \"{s}\"\n", .{msg.data});
    }
}

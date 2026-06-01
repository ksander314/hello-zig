const std = @import("std");
const net = std.Io.net;

const PORT = 12345;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const addr = try net.IpAddress.parseIp4("127.0.0.1", PORT);
    var sock = try addr.bind(io, .{ .mode = .dgram });
    defer sock.close(io);
    std.debug.print("server: слушаю 127.0.0.1:{d}\n", .{PORT});

    var buf: [256]u8 = undefined;
    while (true) {
        const msg = sock.receive(io, &buf) catch |e| {
            std.debug.print("server: ошибка receive: {s}\n", .{@errorName(e)});
            return;
        };
        std.debug.print("server <- \"{s}\" (от :{d})\n", .{ msg.data, msg.from.getPort() });
        var out: [256]u8 = undefined;
        const reply = try std.fmt.bufPrint(&out, "echo: {s}", .{msg.data});
        try sock.send(io, &msg.from, reply);
    }
}

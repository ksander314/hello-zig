const std = @import("std");
const Io = std.Io;
const root = @import("hello_zig");
const add = root.add;

const Point = struct {
    x: i32,
    y: i32,
};

fn plusOne(a: i64) i64 {
    return a + 1;
}

// «горутина»: считает сумму 0..n, сообщает о завершении и возвращает результат.
// Бежит на пуле потоков, который рантайм уже спрятал внутри init.io.
fn sumTo(id: u32, n: u64) u64 {
    var sum: u64 = 0;
    var i: u64 = 0;
    while (i < n) : (i += 1) sum += i;
    std.debug.print("  [worker {d}] готов (n={d})\n", .{ id, n });
    return sum;
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    const name: []const u8 = if (args.len >= 2) args[1] else "world";

    var stdout_buffer: [1024]u8 = undefined;
    var stdout_file_writer: Io.File.Writer = .init(.stdout(), init.io, &stdout_buffer);
    const out = &stdout_file_writer.interface;
    defer out.flush() catch {};

    try out.print("Hello, {s} {d}!\n", .{ name, plusOne(1) });

    try out.print("{d}\n", .{add(1, 2)});

    // --- конкурентность: 3 «горутины» через init.io (пул потоков) ---
    const io = init.io;
    try out.print("\nзапускаю 3 воркера конкурентно...\n", .{});
    try out.flush(); // показать сообщение до старта воркеров

    // io.async  ==  `go sumTo(...)` : возвращает Future, не блокирует
    var f1 = io.async(sumTo, .{ 1, 100_000_000 });
    var f2 = io.async(sumTo, .{ 2, 200_000_000 });
    var f3 = io.async(sumTo, .{ 3, 300_000_000 });

    // future.await  ==  забрать результат (как чтение из канала)
    try out.print("итоги: {d}, {d}, {d}\n", .{ f1.await(io), f2.await(io), f3.await(io) });
}

const std = @import("std");

// 1) Обычная функция. Но если позвать её в comptime-контексте,
//    её выполнит КОМПИЛЯТОР, и в бинарник попадёт готовое число.
fn fib(n: u64) u64 {
    var a: u64 = 0;
    var b: u64 = 1;
    var i: u64 = 0;
    while (i < n) : (i += 1) {
        const t = a + b;
        a = b;
        b = t;
    }
    return a;
}

// 2) Функция, ВОЗВРАЩАЮЩАЯ тип. Это и есть дженерики в Zig.
fn Pair(comptime A: type, comptime B: type) type {
    return struct {
        first: A,
        second: B,
    };
}

// 3) Обобщённая функция: тип — comptime-параметр.
fn maxOf(comptime T: type, a: T, b: T) T {
    return if (a > b) a else b;
}

pub fn main() void {
    // fib(50) посчитан на КОМПИЛЯЦИИ — в рантайме сложения уже нет
    const f = comptime fib(50);
    std.debug.print("comptime fib(50) = {d}\n", .{f});

    // дженерик-тип создаётся компилятором
    const IntStr = Pair(i32, []const u8);
    const p: IntStr = .{ .first = 42, .second = "hi" };
    std.debug.print("Pair: {d}, {s}\n", .{ p.first, p.second });

    // одна функция — разные типы, проверка типов на компиляции
    std.debug.print("max i32 = {d}\n", .{maxOf(i32, 3, 9)});
    std.debug.print("max f64 = {d}\n", .{maxOf(f64, 2.5, 1.5)});

    // 4) Рефлексия: пройтись по полям структуры НА ЭТАПЕ КОМПИЛЯЦИИ
    const fields = @typeInfo(IntStr).@"struct".fields;
    std.debug.print("IntStr имеет {d} поля:\n", .{fields.len});
    inline for (fields) |field| {
        std.debug.print("  {s}: {s}\n", .{ field.name, @typeName(field.type) });
    }
}

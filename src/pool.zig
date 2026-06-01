const std = @import("std");

const NUM_WORKERS = 4;
const NUM_JOBS = 12;

const Job = u32;
const Result = struct { worker: u32, job: u32, value: u64 };

// Воркер: тянет задачи из jobs, пока очередь не закрыта, и кладёт результаты в results.
fn worker(io: std.Io, id: u32, jobs: *std.Io.Queue(Job), results: *std.Io.Queue(Result)) void {
    while (true) {
        const job = jobs.getOne(io) catch break; // jobs закрыта -> выходим
        const jv: u64 = job;
        const value = jv * jv; // "работа"
        std.debug.print("  worker {d} обработал job {d} -> {d}\n", .{ id, job, value });
        results.putOne(io, .{ .worker = id, .job = job, .value = value }) catch break;
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;

    var jobs_buf: [4]Job = undefined; // маленький буфер -> backpressure
    var jobs: std.Io.Queue(Job) = .init(&jobs_buf);

    var results_buf: [NUM_JOBS]Result = undefined;
    var results: std.Io.Queue(Result) = .init(&results_buf);

    // 1) поднять пул воркеров (ждут на jobs)
    var pool: std.Io.Group = .init;
    var id: u32 = 1;
    while (id <= NUM_WORKERS) : (id += 1)
        pool.async(io, worker, .{ io, id, &jobs, &results });

    // 2) накидать задачи и закрыть очередь
    var j: Job = 1;
    while (j <= NUM_JOBS) : (j += 1) try jobs.putOne(io, j);
    jobs.close(io);

    // 3) собрать ровно NUM_JOBS результатов
    var total: u64 = 0;
    var got: u32 = 0;
    while (got < NUM_JOBS) : (got += 1) total += (try results.getOne(io)).value;

    // 4) дождаться воркеров
    try pool.await(io);

    std.debug.print("собрано {d} результатов, сумма квадратов = {d}\n", .{ got, total });
}

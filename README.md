# hello-zig

[![CI](https://github.com/ksander314/hello-zig/actions/workflows/ci.yml/badge.svg)](https://github.com/ksander314/hello-zig/actions/workflows/ci.yml)

A small playground for learning **Zig 0.16** — built around the language's new
`std.Io` interface, where memory, I/O, concurrency, and networking are all
*injected* through an `Io` value rather than baked into a runtime.

## Requirements

- Zig **0.16.0** (the project uses the post-"writergate" `std.Io` APIs, which
  differ from earlier releases).

## Build steps

| Command | Source | What it does |
| --- | --- | --- |
| `zig build run` | `src/main.zig` | Greeting + 3 concurrent `io.async` futures |
| `zig build pool` | `src/pool.zig` | Worker pool: `Io.Group` + two `Io.Queue` channels |
| `zig build server` | `src/udp_server.zig` | UDP echo server over `std.Io.net` |
| `zig build client` | `src/udp_client.zig` | UDP client over `std.Io.net` |
| `zig build reliable` | `src/reliable.zig` | Reliable layer over UDP (stop-and-wait) |
| `zig build test` | `src/root.zig`, `src/reliable.zig` | Run all unit tests |
| `zig build` | — | Compile + install `hello_zig` into `zig-out/` |

`zig build run -- <args>` and `zig build reliable -- <args>` forward arguments
to the program.

## What's inside

- **`main.zig`** — greeting that reads an optional name from the args, then
  spawns three goroutine-style tasks with `io.async` and awaits their results.
- **`pool.zig`** — a classic worker pool: N workers pull jobs off one
  `Io.Queue`, push results to another, coordinated by an `Io.Group`.
- **`udp_server.zig` / `udp_client.zig`** — two separate processes exchanging
  datagrams over `std.Io.net`. Run the server in one terminal, the client in
  another.
- **`reliable.zig`** — a thin reliable-delivery layer over UDP (stop-and-wait
  ARQ): sequence numbers, ACKs, timeout-based retransmission, and duplicate
  detection, with a tunable packet-loss simulator. Bundled into an `Endpoint`
  struct with colocated unit tests.
- **`root.zig`** — the library module exposed to consumers of the package.
- **`comptime_demo.zig`** — standalone examples of compile-time evaluation,
  generics (functions returning types), and `@typeInfo` reflection
  (`zig run src/comptime_demo.zig`).

### Try the reliable layer under packet loss

```sh
# terminal 1 — receiver
zig build reliable -- recv 9001 9000 0.4
# terminal 2 — sender   (role  my_port  peer_port  loss_probability)
zig build reliable -- send 9000 9001 0.4
```

Crank the loss up to `0.7` and watch retransmissions and de-duplication still
deliver every message, in order.

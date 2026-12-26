pub fn main(init: Init) !void {
    try machine(init);
}

fn machine(init: Init) !void {
    const arena = init.arena.allocator();
    var reader: std.Io.Reader = .fixed(
        \\simple {
        \\  events {
        \\    speed {
        \\      zig [[Speed]],
        \\      cpp [[Speed]]
        \\    },
        \\    red, yellow, green,
        \\  },
        \\  actions {
        \\    has_pedestrian [[hasPedestrian()]]
        \\  },
        \\  guards {
        \\    accelerate [[accelarate()]],
        \\    harsh_stop [[harhsStop()]],
        \\  },
        \\  states {
        \\    running from [[running.hsml]],
        \\    pausing,
        \\    accelerating,
        \\    stopping {
        \\      events { police },
        \\      states { chilling, resting from [[resting.hsml]] }
        \\    },
        \\  },
        \\  transitions {
        \\    *(pausing, _) when (has_pedestrian, has_pedestrian)
        \\                  call (accelerate, accelerate)
        \\                  goto accelerating,
        \\
        \\     (running, red) call (harsh_stop)
        \\                    goto pausing,
        \\     (running, yellow) call (soft_stop)
        \\                       goto pausing,
        \\     (running, green) when (has_pedestrian)
        \\                      call (harsh_stop)
        \\                      goto pausing,
        \\
        \\     (_, speed) when (stable_speed)
        \\                goto running,
        \\  },
        \\}
    );

    var start: std.Io.Timestamp = .now(init.io, .awake);
    const scanner: hsml.Scanner = try .scan(init.gpa, &reader);
    defer scanner.deinit(init.gpa);
    std.debug.print("Scanning took {f}\n", .{start.untilNow(init.io, .awake)});

    start = .now(init.io, .awake);
    const tree: hsml.Tree = try .parse(arena, scanner.content, scanner.tokens);
    std.debug.print("Parsing took {f}\n", .{start.untilNow(init.io, .awake)});

    start = .now(init.io, .awake);
    const sm: hsml.Machine = try .walk(arena, .{
        .content = scanner.content,
        .tokens = scanner.tokens,

        .root = tree.root,
        .eof = tree.eof,
        .nodes = tree.nodes,
    });
    std.debug.print("Walking took {f}\n", .{start.untilNow(init.io, .awake)});

    std.debug.print("\nState machine:\n{f}\n", .{sm.states[sm.root].formatter(sm.states, 0)});
}

const hsml = @import("hsml");

const std = @import("std");
const Init = std.process.Init;

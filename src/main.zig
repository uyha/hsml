pub fn main(init: Init) !void {
    try generate(init);
}

fn generate(init: Init) !void {
    const arena = init.arena.allocator();
    var reader: std.Io.Reader = .fixed(
        \\simple {
        \\  regions { pausing, pausing },
        \\  events { red, yellow, green, speed },
        \\  states { pausing, accelerating },
        \\  actions {
        \\    hello,
        \\    goodbye {
        \\      zig [[std.debug.print("{s}, World\n", .{"Goodbye"});]],
        \\    }
        \\  }
        \\  transitions {
        \\     (pausing, green) when (has_gas)
        \\                      call (hello)
        \\                      goto accelerating,
        \\
        \\     (accelerating, red) call (goodbye)
        \\                         goto pausing,
        \\     (accelerating, green) call (hello)
        \\                           goto pausing,
        \\
        \\     (accelerating, yellow) when (has_gas)
        \\                            call (goodbye)
        \\                            goto accelerating,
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
    const machine: hsml.Machine = try .walk(arena, .{
        .content = scanner.content,
        .tokens = scanner.tokens,

        .root = tree.root,
        .eof = tree.eof,
        .nodes = tree.nodes,
    });
    std.debug.print("Walking took {f}\n", .{start.untilNow(init.io, .awake)});

    start = .now(init.io, .awake);
    const ir: hsml.Ir = try .analyze(init.gpa, machine.root, machine.states);
    defer ir.deinit(init.gpa);
    std.debug.print("Analyzing took {f}\n", .{start.untilNow(init.io, .awake)});
    std.debug.print("\n", .{});

    var buffer: [1024]u8 = undefined;
    var cwd = try std.Io.Dir.cwd().openDir(init.io, ".", .{});
    var file = try cwd.createFile(init.io, "examples/Machine.zig", .{});
    defer file.close(init.io);
    var file_writer = file.writer(init.io, &buffer);
    const writer: *std.Io.Writer = &file_writer.interface;

    start = .now(init.io, .awake);
    try hsml.gen.Zig.generate(ir, writer);
    std.debug.print("Generate took {f}\n", .{start.untilNow(init.io, .awake)});
}

const hsml = @import("hsml");

const std = @import("std");
const Init = std.process.Init;

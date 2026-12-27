pub fn main(init: Init) !void {
    try generate(init);
}

fn generate(init: Init) !void {
    const arena = init.arena.allocator();
    var reader: std.Io.Reader = .fixed(
        \\simple {
        \\  events { speed, red, yellow, green },
        \\  states { pausing, accelerating },
        \\  transitions {
        \\    *(pausing, _) goto accelerating,
        \\
        \\     (accelerating, red) goto pausing,
        \\
        \\     (_, speed) goto running,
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
    std.debug.print("\n", .{});

    var buffer: [1024]u8 = undefined;
    var stdout = std.Io.File.stdout();
    var stdout_writer = stdout.writer(init.io, &buffer);
    const writer: *std.Io.Writer = &stdout_writer.interface;

    start = .now(init.io, .awake);
    const regions = try machine.regions(init.gpa);
    defer init.gpa.free(regions);

    try writer.print("regions: [{}]State = .{{\n", .{regions.len});
    for (regions) |region| {
        switch (region) {
            .any => @panic("_ cannot be a start state"),
            .named => |named| try writer.print(
                \\    {s}
                \\
            , .{named}),
        }
    }
    try writer.print(
        \\}}
        \\
    , .{});

    try writer.print(
        \\
        \\const Machine = @This();
        \\
        \\
    , .{});

    try writer.print(
        \\pub const State = enum {{
        \\
    , .{});
    for (machine.states) |state| {
        try writer.print(
            \\    {s},
            \\
        , .{state.name});
    }
    try writer.print(
        \\}}
        \\
        \\
    , .{});

    const root = machine.states[machine.root];
    if (root.body == .full) {
        const full = root.body.full;

        try writer.print("pub const Event = enum {{\n", .{});
        for (full.events) |event| {
            try writer.print("    {s},\n", .{event.name});
        }
        try writer.print(
            \\}}
            \\
            \\
        , .{});

        try writer.print(
            \\pub fn process(self: *Machine, event: Event) void {{
            \\    for (0..{}) |i| {{
            \\        switch(self.regions[i]) {{
            \\
        , .{regions.len});
        for (full.transitions) |tran| {
            switch (tran.from) {
                .named => |named| {
                    try writer.print(
                        \\            .{s} => {{
                        \\
                    , .{named});

                    try writer.print(
                        \\            }},
                        \\
                    , .{});
                },
                .any => {},
            }
        }
        try writer.print(
            \\        }}
            \\    }}
            \\}}
            \\
        , .{});
    }
    try writer.flush();

    std.debug.print("Generate took {f}\n", .{start.untilNow(init.io, .awake)});
}

const hsml = @import("hsml");

const std = @import("std");
const Init = std.process.Init;

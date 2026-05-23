const std = @import("std");
const builtin = @import("builtin");

const max_file_size = 64 * 1024 * 1024;
const enable_color = true;

const Color = struct {
    const reset = "\x1b[0m";
    const branch = "\x1b[90m";
    const key = "\x1b[36m";
    const string = "\x1b[32m";
    const number = "\x1b[33m";
    const boolean = "\x1b[35m";
    const null_value = "\x1b[90m";
    const container = "\x1b[34m";
    const file = "\x1b[1;37m";
};

pub fn main(init: std.process.Init) !void {
    configureConsoleOutput();

    const allocator = init.gpa;

    var stdout_buffer: [4096]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(init.io, &stdout_buffer);
    const out = &stdout_writer.interface;
    defer out.flush() catch {};

    var args = try std.process.Args.Iterator.initAllocator(init.minimal.args, allocator);
    defer args.deinit();

    const exe_name = args.next() orelse "json-tree";
    const file_path = args.next() orelse {
        std.debug.print("Usage: {s} <file.json>\n", .{exe_name});
        return error.InvalidArguments;
    };

    if (args.next() != null) {
        std.debug.print("Usage: {s} <file.json>\n", .{exe_name});
        return error.InvalidArguments;
    }

    const input = std.Io.Dir.cwd().readFileAlloc(init.io, file_path, allocator, .limited(max_file_size)) catch |err| {
        std.debug.print("error: failed to read '{s}': {s}\n", .{ file_path, @errorName(err) });
        return err;
    };
    defer allocator.free(input);

    var parsed = std.json.parseFromSlice(std.json.Value, allocator, input, .{}) catch |err| {
        std.debug.print("error: failed to parse JSON in '{s}': {s}\n", .{ file_path, @errorName(err) });
        return err;
    };
    defer parsed.deinit();

    var ancestors: std.ArrayList(bool) = .empty;
    defer ancestors.deinit(allocator);

    try writeColored(out, Color.file, file_path);
    try out.writeAll("\n");
    try printNode(out, allocator, &ancestors, "root", parsed.value, true);
}

fn configureConsoleOutput() void {
    if (builtin.os.tag == .windows) {
        _ = windows.SetConsoleOutputCP(65001);
        const stdout = windows.GetStdHandle(windows.std_output_handle);
        if (stdout) |handle| {
            var mode: u32 = 0;
            if (windows.GetConsoleMode(handle, &mode) != 0) {
                _ = windows.SetConsoleMode(handle, mode | windows.enable_virtual_terminal_processing);
            }
        }
    }
}

const windows = if (builtin.os.tag == .windows) struct {
    const std_output_handle: u32 = 0xfffffff5;
    const enable_virtual_terminal_processing: u32 = 0x0004;

    extern "kernel32" fn SetConsoleOutputCP(wCodePageID: u32) callconv(.winapi) i32;
    extern "kernel32" fn GetStdHandle(nStdHandle: u32) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetConsoleMode(hConsoleHandle: *anyopaque, lpMode: *u32) callconv(.winapi) i32;
    extern "kernel32" fn SetConsoleMode(hConsoleHandle: *anyopaque, dwMode: u32) callconv(.winapi) i32;
} else struct {};

fn printNode(
    writer: *std.Io.Writer,
    allocator: std.mem.Allocator,
    ancestors: *std.ArrayList(bool),
    label: []const u8,
    value: std.json.Value,
    is_last: bool,
) anyerror!void {
    try writePrefix(writer, ancestors.items, is_last);
    try writeColored(writer, Color.key, label);
    try writer.writeAll(": ");
    try writeValueSummary(writer, value);
    try writer.writeAll("\n");

    try ancestors.append(allocator, is_last);
    defer _ = ancestors.pop();

    switch (value) {
        .object => |object| try printObject(writer, allocator, ancestors, object),
        .array => |array| try printArray(writer, allocator, ancestors, array.items),
        else => {},
    }
}

fn printObject(
    writer: *std.Io.Writer,
    allocator: std.mem.Allocator,
    ancestors: *std.ArrayList(bool),
    object: std.json.ObjectMap,
) anyerror!void {
    var iterator = object.iterator();
    var index: usize = 0;
    const count = object.count();

    while (iterator.next()) |entry| : (index += 1) {
        try printNode(
            writer,
            allocator,
            ancestors,
            entry.key_ptr.*,
            entry.value_ptr.*,
            index + 1 == count,
        );
    }
}

fn printArray(
    writer: *std.Io.Writer,
    allocator: std.mem.Allocator,
    ancestors: *std.ArrayList(bool),
    items: []const std.json.Value,
) anyerror!void {
    for (items, 0..) |item, index| {
        var label_buffer: [32]u8 = undefined;
        const label = try std.fmt.bufPrint(&label_buffer, "[{d}]", .{index});
        try printNode(writer, allocator, ancestors, label, item, index + 1 == items.len);
    }
}

fn writePrefix(writer: *std.Io.Writer, ancestors: []const bool, is_last: bool) !void {
    for (ancestors) |ancestor_is_last| {
        if (ancestor_is_last) {
            try writer.writeAll("    ");
        } else {
            try writeColored(writer, Color.branch, "│   ");
        }
    }

    try writeColored(writer, Color.branch, if (is_last) "└── " else "├── ");
}

fn writeValueSummary(writer: *std.Io.Writer, value: std.json.Value) !void {
    switch (value) {
        .null => try writeColored(writer, Color.null_value, "null"),
        .bool => |boolean| try writeFormattedColored(writer, Color.boolean, "{}", .{boolean}),
        .integer => |integer| try writeFormattedColored(writer, Color.number, "{d}", .{integer}),
        .float => |float| try writeFormattedColored(writer, Color.number, "{d}", .{float}),
        .number_string => |number| try writeColored(writer, Color.number, number),
        .string => |string| {
            try writer.writeAll(Color.string);
            try std.json.Stringify.value(string, .{}, writer);
            try writer.writeAll(Color.reset);
        },
        .array => |array| try writeFormattedColored(writer, Color.container, "array[{d}]", .{array.items.len}),
        .object => |object| try writeFormattedColored(writer, Color.container, "object{{{d}}}", .{object.count()}),
    }
}

fn writeColored(writer: *std.Io.Writer, color: []const u8, text: []const u8) !void {
    if (enable_color) try writer.writeAll(color);
    try writer.writeAll(text);
    if (enable_color) try writer.writeAll(Color.reset);
}

fn writeFormattedColored(writer: *std.Io.Writer, color: []const u8, comptime fmt: []const u8, args: anytype) !void {
    if (enable_color) try writer.writeAll(color);
    try writer.print(fmt, args);
    if (enable_color) try writer.writeAll(Color.reset);
}

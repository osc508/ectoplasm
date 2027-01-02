//! Lets the search of a surface find text that a program has scrolled out of
//! view. The cells don't have that text, but the program's OSC 508 tree can.
//!
//! While the tree has such text, the results are what's found in it, followed
//! by what's in the cells elsewhere on the screen, such as in a prompt. The
//! search thread still finds what to highlight in the cells, but its count and
//! its current match aren't used.
const TreeSearch = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const a11y = @import("a11y/main.zig");
const terminal = @import("terminal/main.zig");
const Flattened = terminal.highlight.Flattened;
const Pin = terminal.Pin;
const Tree = terminal.osc508.Tree;
const Area = a11y.text.Area;
const ViewportSearch = terminal.search.Viewport;
const PageListFormatter = terminal.formatter.PageListFormatter;
const treesearch = terminal.osc508.search;

gpa: Allocator,
needle: []const u8,

/// What was found last, or null while the cells have everything.
results: ?Results = null,

/// The current match.
current: ?Current = null,

/// What was last reported by the search of the cells, for when the tree isn't
/// used any more.
cells_total: ?usize = null,
cells_selected: ?usize = null,

pub const Current = union(enum) {
    tree: struct { node: u32, nth: usize },
    /// Which one it is of those in the cells only.
    cells: usize,
};

pub const Results = struct {
    arena: ArenaAllocator,
    tree: []const treesearch.Match,
    cells: []const Flattened,

    pub fn total(self: *const Results) usize {
        return self.tree.len + self.cells.len;
    }

    fn at(self: *const Results, index: usize) Current {
        if (index >= self.tree.len) return .{ .cells = index - self.tree.len };
        const match = self.tree[index];
        return .{ .tree = .{ .node = match.node, .nth = match.nth } };
    }

    fn indexOf(self: *const Results, current: Current) ?usize {
        switch (current) {
            .tree => |v| for (self.tree, 0..) |match, i| {
                if (match.node == v.node and match.nth == v.nth) return i;
            },
            .cells => |i| if (i < self.cells.len) return self.tree.len + i,
        }
        return null;
    }
};

pub fn init(gpa: Allocator, needle: []const u8) Allocator.Error!TreeSearch {
    return .{ .gpa = gpa, .needle = try gpa.dupe(u8, needle) };
}

pub fn deinit(self: *TreeSearch) void {
    if (self.results) |*v| v.arena.deinit();
    self.gpa.free(self.needle);
    self.* = undefined;
}

/// Search again. The terminal has to be locked.
pub fn update(self: *TreeSearch, tree_: ?*const Tree, screen: *terminal.Screen) Allocator.Error!void {
    var arena: ArenaAllocator = .init(self.gpa);
    errdefer arena.deinit();
    const alloc = arena.allocator();

    const results: ?Results = results: {
        const tree = tree_ orelse break :results null;
        const found = try treesearch.find(alloc, tree, self.needle) orelse break :results null;
        const cells = try self.findCells(alloc, tree, found.on_screen, screen);
        break :results .{ .arena = arena, .tree = found.matches, .cells = cells };
    };
    if (results == null) arena.deinit();

    if (self.results) |*old| old.arena.deinit();
    self.results = results;
    if (self.results) |*v| {
        if (self.current) |current| if (v.indexOf(current) == null) {
            self.current = null;
        };
    } else self.current = null;
}

/// What's found in the cells, other than in the elements of `searched`.
fn findCells(
    self: *TreeSearch,
    alloc: Allocator,
    tree: *const Tree,
    searched: []const u32,
    screen: *terminal.Screen,
) Allocator.Error![]const Flattened {
    var search: ViewportSearch = try .init(self.gpa, self.needle);
    defer search.deinit();
    _ = try search.update(&screen.pages);

    var out: std.ArrayList(Flattened) = .empty;
    matches: while (search.next()) |match| {
        const point = screen.pages.pointFromPin(.active, match.startPin()) orelse continue;
        const coord = point.active;
        for (searched) |id| {
            const area = areaOf(tree, id, screen) orelse continue;
            if (coord.y >= area.row and coord.y < area.row + area.rows and
                coord.x >= area.col and coord.x < area.col + area.cols) continue :matches;
        }
        try out.append(alloc, try match.clone(alloc));
    }
    return out.items;
}

/// Go to the match before this one, or after it. The first is the last in
/// reading order, as in the scrollback. Returns what the program has to scroll
/// into view for it, one after the other. The terminal has to be locked.
pub fn navigate(self: *TreeSearch, to: enum { next, previous }, tree_: ?*const Tree) [2]?u32 {
    const nothing: [2]?u32 = .{ null, null };
    const results = if (self.results) |*v| v else return nothing;
    const total = results.total();
    if (total == 0) return nothing;
    const index: usize = if (self.current) |current| index: {
        const i = results.indexOf(current) orelse break :index total - 1;
        break :index switch (to) {
            .next => if (i == 0) total - 1 else i - 1,
            .previous => if (i == total - 1) 0 else i + 1,
        };
    } else switch (to) {
        .next => total - 1,
        .previous => 0,
    };
    self.current = results.at(index);
    if (self.current.? == .cells) return nothing;
    const tree = tree_ orelse return nothing;
    const match = results.tree[index];
    const node = tree.get(match.node) orelse return nothing;
    if (!treesearch.canScroll(node)) return nothing;
    // A program scrolls no further than it has to, so text from above would
    // end up in the first row, where the search bar can hide it. What comes
    // before it takes that row instead.
    const before = if (match.before) |id| before: {
        const other = tree.get(id) orelse break :before null;
        break :before if (treesearch.canScroll(other)) id else null;
    } else null;
    return .{ before, match.node };
}

/// What to say when there's no match to go to.
pub const nothing_found = "No results";

/// What a screen reader should say about the current match: the sentence that
/// it's in, and its number. The terminal has to be locked.
pub fn spoken(self: *const TreeSearch, arena: Allocator, tree_: ?*const Tree) Allocator.Error![:0]const u8 {
    const results = if (self.results) |*v| v else return nothing_found;
    const index = self.selected() orelse return nothing_found;
    const text: []const u8 = text: {
        // What's in the cells elsewhere has no element to take it from.
        const current = switch (self.current.?) {
            .tree => |v| v,
            .cells => break :text self.needle,
        };
        const tree = tree_ orelse break :text self.needle;
        const node = tree.get(current.node) orelse break :text self.needle;
        break :text try treesearch.sentence(
            arena,
            node.value orelse node.label orelse break :text self.needle,
            self.needle,
            current.nth,
        ) orelse self.needle;
    };
    return try arena.printSentinel(
        "{s}{s} {} of {}",
        .{
            text,
            if (std.mem.findScalar(u8, ".!?", text[text.len - 1]) == null) "," else "",
            index + 1,
            results.total(),
        },
        0,
    );
}

/// The number of the current match, counted from the last one as in the
/// scrollback.
pub fn selected(self: *const TreeSearch) ?usize {
    const results = if (self.results) |*v| v else return null;
    const index = results.indexOf(self.current orelse return null) orelse return null;
    return results.total() - 1 - index;
}

/// Where the current match is on the screen, as one highlight for each row,
/// or nothing if it's out of view. The terminal has to be locked.
pub fn highlight(
    self: *const TreeSearch,
    alloc: Allocator,
    tree: *const Tree,
    screen: *terminal.Screen,
) Allocator.Error![]const Flattened {
    const results = if (self.results) |*v| v else return &.{};
    switch (self.current orelse return &.{}) {
        .cells => |i| {
            const match = try alloc.alloc(Flattened, 1);
            match[0] = try results.cells[i].clone(alloc);
            return match;
        },
        .tree => |v| {
            const index = results.indexOf(self.current.?) orelse return &.{};
            const area = areaOf(tree, v.node, screen) orelse return &.{};
            return try locate(alloc, screen, area, self.needle, v.nth, results.tree[index].of);
        },
    }
}

fn areaOf(tree: *const Tree, id: u32, screen: *const terminal.Screen) ?Area {
    const node = tree.get(id) orelse return null;
    return .clip(
        node.bounds orelse return null,
        if (tree.region) |r| @as(i64, screen.cursor.y) - r.above() else 0,
        screen.pages.cols,
        screen.pages.rows,
    );
}

/// Find the `nth` of `of` matches in an area. If it has more or fewer, then
/// only part of the text is in view or it's shown in other words, so there's
/// no telling which one it is.
fn locate(
    alloc: Allocator,
    screen: *terminal.Screen,
    area: Area,
    needle_: []const u8,
    nth: usize,
    of: usize,
) Allocator.Error![]const Flattened {
    const needle = try treesearch.normalize(alloc, needle_);
    const pages = &screen.pages;

    var pins: terminal.formatter.PinMap.Map = .empty;
    var formatted: std.Io.Writer.Allocating = .init(alloc);
    var f: PageListFormatter = .init(pages, .{ .emit = .plain, .trim = true });
    f.top_left = pages.pin(.{ .active = .{
        .x = @intCast(area.col),
        .y = @intCast(area.row),
    } }) orelse return &.{};
    f.bottom_right = pages.pin(.{ .active = .{
        .x = @intCast(area.col + area.cols - 1),
        .y = @intCast(area.row + area.rows - 1),
    } });
    f.rectangle = true;
    f.pin_map = .{ .alloc = alloc, .map = &pins };
    f.format(&formatted.writer) catch return error.OutOfMemory;

    // As `normalize`, but remembering where each byte is.
    var text: std.ArrayList(u8) = .empty;
    var places: std.ArrayList(Pin) = .empty;
    for (formatted.written(), 0..) |c, i| {
        const pin = pins.get(i) orelse break;
        const space = std.ascii.isWhitespace(c);
        if (space and (text.items.len == 0 or text.items[text.items.len - 1] == ' ')) continue;
        try text.append(alloc, if (space) ' ' else c);
        try places.append(alloc, pin);
    }

    var count: usize = 0;
    var start: ?usize = null;
    var at: usize = 0;
    while (std.ascii.findIgnoreCasePos(text.items, at, needle)) |i| : (at = i + needle.len) {
        if (count == nth) start = i;
        count += 1;
    }
    if (count != of) return &.{};
    const first = start orelse return &.{};

    var out: std.ArrayList(Flattened) = .empty;
    var from = first;
    for (first..first + needle.len) |i| {
        const last = i + 1 == first + needle.len;
        const a = places.items[i];
        if (!last) {
            const b = places.items[i + 1];
            if (a.node == b.node and a.y == b.y) continue;
        }
        // The space that stands for a line break isn't a cell to highlight.
        const to = if (text.items[i] == ' ' and i > from) i - 1 else i;
        try out.append(alloc, try rowHighlight(alloc, places.items[from], places.items[to]));
        from = i + 1;
    }
    return out.items;
}

fn rowHighlight(alloc: Allocator, from: Pin, to: Pin) Allocator.Error!Flattened {
    var chunks: std.MultiArrayList(Flattened.Chunk) = .empty;
    try chunks.append(alloc, .{
        .node = from.node,
        .serial = from.node.serial,
        .start = from.y,
        .end = from.y + 1,
    });
    return .{ .chunks = chunks, .top_x = from.x, .bot_x = @max(from.x, to.x) };
}

const testing = std.testing;

fn testTree(json: []const u8) !Tree {
    var arena: ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const update_ = try terminal.osc508.Update.parse(arena.allocator(), json);
    return try Tree.apply(testing.allocator, null, &update_);
}

test "search the tree and the cells around it" {
    const alloc = testing.allocator;
    var t: terminal.Terminal = try .init(testing.io, alloc, .{ .cols = 12, .rows = 4 });
    defer t.deinit(alloc);
    var stream = t.vtStream();
    defer stream.deinit();
    stream.nextSlice("the white\r\nwhale whale\r\n\r\n> whale");
    const screen = t.screens.active;

    var tree = try testTree(
        \\{"full":true,"seq":1,"root":1,"focus":5,"name":"t","nodes":[
        \\{"id":1,"role":"group","children":[2,5]},
        \\{"id":2,"role":"log","children":[3,4]},
        \\{"id":3,"role":"text","label":"A whale","actions":["scroll_into_view"]},
        \\{"id":4,"role":"text","label":"the white whale whale","bounds":[0,0,12,2]},
        \\{"id":5,"role":"textbox","value":"whale","bounds":[0,3,12,1]}]}
    );
    defer tree.deinit();

    var arena: ArenaAllocator = .init(alloc);
    defer arena.deinit();

    var search: TreeSearch = try .init(alloc, "Whale");
    defer search.deinit();
    try search.update(&tree, screen);
    try testing.expectEqual(4, search.results.?.total());
    try testing.expectEqual(null, search.selected());

    const nothing: [2]?u32 = .{ null, null };

    // The last one is in the prompt, which isn't part of what scrolls.
    try testing.expectEqual(nothing, search.navigate(.next, &tree));
    try testing.expectEqual(0, search.selected());
    try testing.expectEqual(1, (try search.highlight(arena.allocator(), &tree, screen)).len);

    try testing.expectEqual(nothing, search.navigate(.next, &tree));
    try testing.expectEqual(Current{ .tree = .{ .node = 4, .nth = 1 } }, search.current.?);
    const second = try search.highlight(arena.allocator(), &tree, screen);
    try testing.expectEqual(1, second.len);
    try testing.expectEqual(6, second[0].top_x);
    try testing.expectEqual(10, second[0].bot_x);

    // The program has to scroll for the first, which has no place yet.
    _ = search.navigate(.next, &tree);
    try testing.expectEqual([2]?u32{ null, 3 }, search.navigate(.next, &tree));
    try testing.expectEqual(3, search.selected());
    try testing.expectEqualStrings("A whale, 4 of 4", try search.spoken(arena.allocator(), &tree));
    try testing.expectEqual(0, (try search.highlight(arena.allocator(), &tree, screen)).len);

    // It wraps around, and back.
    _ = search.navigate(.next, &tree);
    try testing.expectEqual(0, search.selected());
    try testing.expectEqual([2]?u32{ null, 3 }, search.navigate(.previous, &tree));

    // Without a tree, the cells are all there is.
    try search.update(null, screen);
    try testing.expectEqual(null, search.results);
    try testing.expectEqual(null, search.current);
}

test "what comes before a match is scrolled into view first" {
    const alloc = testing.allocator;
    var t: terminal.Terminal = try .init(testing.io, alloc, .{ .cols = 12, .rows = 2 });
    defer t.deinit(alloc);
    var tree = try testTree(
        \\{"full":true,"seq":1,"root":1,"focus":1,"name":"t","nodes":[
        \\{"id":1,"role":"log","children":[2,3,4]},
        \\{"id":2,"role":"text","label":"Loomings","actions":["scroll_into_view"]},
        \\{"id":3,"role":"text","label":"whale","actions":["scroll_into_view"]},
        \\{"id":4,"role":"text","label":"squid","bounds":[0,0,12,1]}]}
    );
    defer tree.deinit();
    var search: TreeSearch = try .init(alloc, "whale");
    defer search.deinit();
    try search.update(&tree, t.screens.active);
    try testing.expectEqual([2]?u32{ 2, 3 }, search.navigate(.next, &tree));

    var arena: ArenaAllocator = .init(alloc);
    defer arena.deinit();
    try testing.expectEqualStrings("whale, 1 of 1", try search.spoken(arena.allocator(), &tree));

    var missing: TreeSearch = try .init(alloc, "kraken");
    defer missing.deinit();
    try missing.update(&tree, t.screens.active);
    _ = missing.navigate(.next, &tree);
    try testing.expectEqualStrings("No results", try missing.spoken(arena.allocator(), &tree));
}

test "highlight a match that the program wrapped" {
    const alloc = testing.allocator;
    var t: terminal.Terminal = try .init(testing.io, alloc, .{ .cols = 12, .rows = 3 });
    defer t.deinit(alloc);
    var stream = t.vtStream();
    defer stream.deinit();
    stream.nextSlice("| the white\r\n| whale");
    const screen = t.screens.active;

    var tree = try testTree(
        \\{"full":true,"seq":1,"root":1,"focus":1,"name":"t","nodes":[
        \\{"id":1,"role":"log","children":[2,3]},
        \\{"id":2,"role":"text","label":"the white whale","bounds":[2,0,10,2]},
        \\{"id":3,"role":"text","label":"squid","actions":["scroll_into_view"]}]}
    );
    defer tree.deinit();

    var arena: ArenaAllocator = .init(alloc);
    defer arena.deinit();
    var search: TreeSearch = try .init(alloc, "white whale");
    defer search.deinit();
    try search.update(&tree, screen);
    _ = search.navigate(.next, &tree);
    const rows = try search.highlight(arena.allocator(), &tree, screen);
    try testing.expectEqual(2, rows.len);
    try testing.expectEqual(6, rows[0].top_x);
    try testing.expectEqual(10, rows[0].bot_x);
    try testing.expectEqual(2, rows[1].top_x);
    try testing.expectEqual(6, rows[1].bot_x);
}

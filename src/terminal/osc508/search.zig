//! Finds text in a program's tree, which can have text that's scrolled out of
//! view and so isn't in the terminal's cells (§7.7).

const std = @import("std");
const Allocator = std.mem.Allocator;
const ArenaAllocator = std.heap.ArenaAllocator;
const treepkg = @import("tree.zig");
const Node = treepkg.Node;
const Tree = treepkg.Tree;

/// One place where the text was found.
pub const Match = struct {
    /// The element that it's in.
    node: u32,
    /// Which one it is of those in the same element, from 0.
    nth: usize,
    /// How many there are in the element.
    of: usize,
    /// The text before the element, if there's any.
    before: ?u32 = null,
};

pub const Result = struct {
    /// In reading order.
    matches: []const Match,
    /// Every element that was searched and is on the screen, at least partly.
    /// What's in the cells of these has been found already.
    on_screen: []const u32,
};

/// Search the text that the program scrolls: what's out of view, and what's
/// around it on the screen. Returns null if nothing is scrolled out of view,
/// because then the cells have it all. The result is allocated with `arena`.
pub fn find(arena: Allocator, tree: *const Tree, needle: []const u8) Allocator.Error!?Result {
    const wanted = try normalize(arena, needle);
    if (wanted.len == 0) return null;
    const scroller = findScroller(tree) orelse return null;

    var matches: std.ArrayList(Match) = .empty;
    var on_screen: std.ArrayList(u32) = .empty;
    var last: ?u32 = null;
    try visit(arena, tree, scroller, wanted, &last, &matches, &on_screen);
    return .{ .matches = matches.items, .on_screen = on_screen.items };
}

pub fn canScroll(node: *const Node) bool {
    return node.accepts("scroll_into_view");
}

fn visit(
    arena: Allocator,
    tree: *const Tree,
    id: u32,
    needle: []const u8,
    last: *?u32,
    matches: *std.ArrayList(Match),
    on_screen: *std.ArrayList(u32),
) Allocator.Error!void {
    const node = tree.get(id) orelse return;
    if (node.children.len > 0) {
        for (node.children) |child| try visit(arena, tree, child, needle, last, matches, on_screen);
        return;
    }
    if (node.protected or std.mem.eql(u8, node.role, "scrollbar")) return;
    // Without either of these it's on the screen, but not known where, so
    // it's left to the search of the cells.
    if (node.bounds == null and !canScroll(node)) return;
    if (node.bounds != null) try on_screen.append(arena, id);

    // The label of something with a value, such as code, is usually not shown.
    const text = try normalize(arena, node.value orelse node.label orelse return);
    defer last.* = id;
    const count = countOf(text, needle);
    try matches.ensureUnusedCapacity(arena, count);
    for (0..count) |i| matches.appendAssumeCapacity(.{
        .node = id,
        .nth = i,
        .of = count,
        .before = last.*,
    });
}

/// The innermost element that has everything in it that can be scrolled into
/// view.
fn findScroller(tree: *const Tree) ?u32 {
    var search: Scroller = .{ .tree = tree };
    search.visit(tree.root, 0);
    return if (search.len == 0) null else search.common[search.len - 1];
}

const Scroller = struct {
    tree: *const Tree,
    path: [treepkg.max_depth]u32 = undefined,
    common: [treepkg.max_depth]u32 = undefined,
    len: usize = 0,

    fn visit(self: *Scroller, id: u32, depth: usize) void {
        const node = self.tree.get(id) orelse return;
        if (depth == self.path.len) return;
        self.path[depth] = id;
        if (canScroll(node)) {
            const above = self.path[0..@max(depth, 1)];
            if (self.len == 0) {
                @memcpy(self.common[0..above.len], above);
                self.len = above.len;
            } else {
                const shared = std.mem.indexOfDiff(u32, self.common[0..self.len], above);
                self.len = shared orelse self.len;
            }
        }
        for (node.children) |child| self.visit(child, depth + 1);
    }
};

/// The text with every run of spaces and line breaks as one space, because a
/// program wraps its text where the screen ends.
pub fn normalize(alloc: Allocator, text: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = try .initCapacity(alloc, text.len);
    for (text) |c| {
        if (!std.ascii.isWhitespace(c)) {
            out.appendAssumeCapacity(c);
        } else if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') {
            out.appendAssumeCapacity(' ');
        }
    }
    return out.items;
}

/// The sentence that the `nth` match in a text is in, or only the words around
/// it if that's long. Returns null if the text has no such match.
pub fn sentence(
    arena: Allocator,
    text_: []const u8,
    needle_: []const u8,
    nth: usize,
) Allocator.Error!?[]const u8 {
    const text = try normalize(arena, text_);
    const needle = try normalize(arena, needle_);
    if (needle.len == 0) return null;
    var at: usize = 0;
    for (0..nth) |_| at = needle.len + (std.ascii.findIgnoreCasePos(text, at, needle) orelse return null);
    const first = std.ascii.findIgnoreCasePos(text, at, needle) orelse return null;
    const last = first + needle.len;

    const before = 80;
    const after = 160;
    var start = first;
    while (start > 0 and !endsSentence(text, start - 1)) : (start -= 1) {
        if (first - start >= before and text[start - 1] == ' ') break;
    }
    var end = last;
    while (end < text.len and !endsSentence(text, end - 1)) : (end += 1) {
        if (end - last >= after and text[end] == ' ') break;
    }
    return std.mem.trim(u8, text[start..end], " ");
}

/// Whether a sentence ends with the byte at `i`.
fn endsSentence(text: []const u8, i: usize) bool {
    return std.mem.findScalar(u8, ".!?", text[i]) != null and
        (i + 1 == text.len or text[i + 1] == ' ');
}

fn countOf(text: []const u8, needle: []const u8) usize {
    var count: usize = 0;
    var at: usize = 0;
    while (std.ascii.findIgnoreCasePos(text, at, needle)) |i| : (at = i + needle.len) count += 1;
    return count;
}

const testing = std.testing;

fn testTree(json: []const u8) !Tree {
    var arena: ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const update = try treepkg.Update.parse(arena.allocator(), json);
    return try Tree.apply(testing.allocator, null, &update);
}

test "find text that's scrolled out of view" {
    var tree = try testTree(
        \\{"full":true,"seq":1,"root":1,"focus":9,"name":"t","nodes":[
        \\{"id":1,"role":"group","children":[2,3,9]},
        \\{"id":2,"role":"text","label":"whale menu","bounds":[0,0,9,1]},
        \\{"id":3,"role":"log","children":[4,5,8],"bounds":[0,1,9,4]},
        \\{"id":4,"role":"text","label":"The Whale, a  whale","actions":["scroll_into_view"]},
        \\{"id":5,"role":"group","children":[6,7]},
        \\{"id":6,"role":"text","label":"a white whale","bounds":[0,1,9,2]},
        \\{"id":7,"role":"code","label":"whale code","value":"no","bounds":[0,3,9,2]},
        \\{"id":8,"role":"text","label":"whale","actions":["scroll_into_view"]},
        \\{"id":9,"role":"textbox","value":"whale","bounds":[0,5,9,1]}]}
    );
    defer tree.deinit();
    var arena: ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const result = (try find(alloc, &tree, "WHALE")).?;
    try testing.expectEqualSlices(Match, &.{
        .{ .node = 4, .nth = 0, .of = 2 },
        .{ .node = 4, .nth = 1, .of = 2 },
        .{ .node = 6, .nth = 0, .of = 1, .before = 4 },
        .{ .node = 8, .nth = 0, .of = 1, .before = 7 },
    }, result.matches);
    try testing.expectEqualSlices(u32, &.{ 6, 7 }, result.on_screen);

    // Where the program broke the line doesn't matter.
    const wrapped = (try find(alloc, &tree, "a  whale")).?;
    try testing.expectEqual(1, wrapped.matches.len);
    try testing.expectEqual(4, wrapped.matches[0].node);

    try testing.expectEqual(0, (try find(alloc, &tree, "squid")).?.matches.len);
    try testing.expectEqual(null, try find(alloc, &tree, ""));
}

test "the sentence that a match is in" {
    var arena: ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const text = "Call me Ishmael. Some years ago, in\nv1.2, I went. A whale! A whale?";

    try testing.expectEqualStrings("Call me Ishmael.", (try sentence(alloc, text, "call me ishmael", 0)).?);
    try testing.expectEqualStrings("Call me Ishmael.", (try sentence(alloc, text, "ishmael.", 0)).?);
    try testing.expectEqualStrings("Some years ago, in v1.2, I went.", (try sentence(alloc, text, "in v1", 0)).?);
    try testing.expectEqualStrings("A whale!", (try sentence(alloc, text, "whale", 0)).?);
    try testing.expectEqualStrings("A whale?", (try sentence(alloc, text, "whale", 1)).?);
    try testing.expectEqual(null, try sentence(alloc, text, "whale", 2));
    try testing.expectEqual(null, try sentence(alloc, text, " ", 0));

    // A long one is cut between words.
    var long: std.ArrayList(u8) = .empty;
    for (0..100) |_| try long.appendSlice(alloc, "word ");
    try long.appendSlice(alloc, "whale");
    for (0..100) |_| try long.appendSlice(alloc, " word");
    const cut = (try sentence(alloc, long.items, "whale", 0)).?;
    try testing.expect(cut.len < 300);
    try testing.expect(std.mem.startsWith(u8, cut, "word "));
    try testing.expect(std.mem.endsWith(u8, cut, " word"));
}

test "find leaves text that's all in view to the cells" {
    var tree = try testTree(
        \\{"full":true,"seq":1,"root":1,"focus":1,"name":"t","nodes":[
        \\{"id":1,"role":"log","children":[2]},
        \\{"id":2,"role":"text","label":"whale","bounds":[0,0,9,1]}]}
    );
    defer tree.deinit();
    var arena: ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqual(null, try find(arena.allocator(), &tree, "whale"));
}

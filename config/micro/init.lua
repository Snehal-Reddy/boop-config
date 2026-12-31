local micro = import("micro")
local shell = import("micro/shell")
local buffer = import("micro/buffer")
local util = import("micro/util")
local regexp = import("regexp")
local go_os = import("os")

local autoHighlighted = false

function onAnyEvent()
    local bp = micro.CurPane()
    if bp == nil or bp.Buf == nil or bp.Cursor == nil then
        return
    end
    if not bp.Cursor:HasSelection() then
        if autoHighlighted then
            bp.Buf.HighlightSearch = false
            autoHighlighted = false
        end
        return
    end

    local s1 = -bp.Cursor.CurSelection[1]
    local s2 = -bp.Cursor.CurSelection[2]
    if s1.Y ~= s2.Y then
        if autoHighlighted then
            bp.Buf.HighlightSearch = false
            autoHighlighted = false
        end
        return
    end

    local sel = util.String(bp.Cursor:GetSelection())
    local charCount = util.CharacterCountInString(sel)
    if charCount < 2 or charCount > 100 or sel:match("^%s+$") ~= nil then
        if autoHighlighted then
            bp.Buf.HighlightSearch = false
            autoHighlighted = false
        end
        return
    end

    local startLoc, endLoc = s1, s2
    if s1:GreaterThan(s2) then
        startLoc, endLoc = s2, s1
    end

    -- Smart VS Code style: whole-word match (\b...\b) when a complete word is selected,
    -- otherwise exact literal substring match
    local curLine = bp.Buf:Line(startLoc.Y)
    local lineLen = util.CharacterCountInString(curLine)
    local isWord = sel:match("^[%w_]+$") ~= nil
    if isWord then
        if startLoc.X > 0 and util.IsWordChar(util.RuneAt(curLine, startLoc.X - 1)) then
            isWord = false
        elseif endLoc.X < lineLen and util.IsWordChar(util.RuneAt(curLine, endLoc.X)) then
            isWord = false
        end
    end

    local pattern
    if isWord then
        pattern = "(?-i)\\b" .. sel .. "\\b"
    else
        pattern = "(?-i)" .. regexp.QuoteMeta(sel)
    end

    bp.Buf.LastSearch = pattern
    bp.Buf.LastSearchRegex = true
    bp.Buf.HighlightSearch = true
    autoHighlighted = true
end

local surroundPairs = {
    ["("] = ")",
    ["["] = "]",
    ["{"] = "}",
    ['"'] = '"',
    ["'"] = "'",
    ["`"] = "`",
}

function preRune(bp, r)
    local closeChar = surroundPairs[r]
    if closeChar == nil or not bp.Cursor:HasSelection() then
        return true
    end

    local s1 = -bp.Cursor.CurSelection[1]
    local s2 = -bp.Cursor.CurSelection[2]
    local startLoc, endLoc = s1, s2
    if s1:GreaterThan(s2) then
        startLoc, endLoc = s2, s1
    end
    local curLoc = -bp.Cursor.Loc
    local backward = curLoc.Y < endLoc.Y or (curLoc.Y == endLoc.Y and curLoc.X < endLoc.X)

    -- Insert closing delimiter at end first so startLoc coordinates don't shift
    bp.Buf:Insert(endLoc, closeChar)
    bp.Buf:Insert(startLoc, r)

    -- Keep the wrapped text selected and preserve selection direction (OrigSelection)
    local newStart = buffer.Loc(startLoc.X + 1, startLoc.Y)
    local newEndX = (startLoc.Y == endLoc.Y) and (endLoc.X + 1) or endLoc.X
    local newEnd = buffer.Loc(newEndX, endLoc.Y)

    bp.Cursor:SetSelectionStart(newStart)
    bp.Cursor:SetSelectionEnd(newEnd)
    if backward then
        bp.Cursor.OrigSelection[1] = newEnd
        bp.Cursor.Loc = newStart
    else
        bp.Cursor.OrigSelection[1] = newStart
        bp.Cursor.Loc = newEnd
    end
    bp.Cursor:Relocate()
    bp.Cursor:StoreVisualX()

    return false
end

-- Register rumdl with the built-in linter plugin.
function postinit()
    -- The linter plugin exposes itself as a global; import("linter") hands back
    -- a table that panics on access in micro 2.x.
    if type(linter) == "table" and type(linter.makeLinter) == "function" then
        linter.makeLinter("rumdl", "markdown", "rumdl", {"check", "%f"}, "%f:%l:%c: %m")
    end
end

function toggleWrap(bp)
    local buf = bp.Buf
    if buf.Settings["softwrap"] then
        buf:SetOption("softwrap", "false")
    else
        buf:SetOption("softwrap", "true")
    end
end

local function resolveLeaf()
    local local_leaf = go_os.Getenv("HOME") .. "/.local/bin/leaf"
    local _, err = go_os.Stat(local_leaf)
    if err == nil then
        return local_leaf
    end
    return "leaf"
end

-- Alt-m: Open leaf in a bottom split pane (up-and-down layout) with live watch mode
function previewMarkdown(bp)
    local file = bp.Buf.AbsPath
    if file == "" then
        return
    end
    local leaf = resolveLeaf()
    if go_os.Getenv("ZELLIJ") ~= "" then
        shell.ExecCommand("zellij", "run", "-d", "down", "-c", "--", "sh", "-c", 'unset KITTY_PID; exec "$1" --watch "$2"', "sh", leaf, file)
    else
        shell.RunInteractiveShell(string.format("unset KITTY_PID; %q --watch %q", leaf, file), false, false)
    end
end

-- Alt-M (Alt+Shift+m): Open leaf in a floating pane (or inline if outside Zellij)
function previewMarkdownFloating(bp)
    local file = bp.Buf.AbsPath
    if file == "" then
        return
    end
    local leaf = resolveLeaf()
    if go_os.Getenv("ZELLIJ") ~= "" then
        shell.ExecCommand("zellij", "run", "-f", "-c", "--", "sh", "-c", 'unset KITTY_PID; exec "$1" --watch "$2"', "sh", leaf, file)
    else
        previewMarkdown(bp)
    end
end

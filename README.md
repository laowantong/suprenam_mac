# Suprenam Mac

Suprenam Mac renames batches of files and folders using your text editor. Drop a Finder selection onto the app, edit the names with your editor’s search and replace, regular expressions, or multiple cursors, then review the proposed changes before applying them.

## Install Suprenam

Suprenam Mac runs on macOS 14 or later and uses the system frameworks. A prebuilt version is available [here](https://github.com/laowantong/suprenam_mac/releases). Download the app archive, unzip it, and copy `Suprenam-Mac.app` to **Applications**.

To compile or run the tests from a source checkout, follow the [build instructions](DEVELOPMENT.md).

### Add Suprenam to the Finder toolbar

Open **Applications** in the Finder. Hold <kbd>⌘</kbd> and drag **Suprenam-Mac.app** onto the Finder toolbar. Release the app when the other toolbar items make room for it. From then on, you can drop files and folders onto that toolbar icon.

## Choose what to rename

Drop the items onto Suprenam in the Finder or onto its toolbar icon. The contents of the editable list depend on what you drop.

| What you drop | What Suprenam puts in the editable list |
| --- | --- |
| Several files or folders | One row per selected item. To include a folder’s children alongside other items, select those children explicitly. |
| One ordinary folder | One row for the folder itself and one for each immediate child, including hidden files and subfolders. Each subfolder is a single row. |
| One regular file ending in `.txt` | One row per item named in the file. |
| One other regular file | One row for the file’s own name. |
| One macOS package or symbolic link | One row for the package or link itself. |

### What happens if you drop a list of paths?

Dropping a single `.txt` file is equivalent to dropping the items whose paths it lists. With absolute paths, you can save `batch.txt` anywhere and include items from different folders. For example, dropping a list with these three lines selects `foo.jpg`, `bar.png`, and `zig.zog` just as if you had dropped all three together.

```text
/Users/alex/Pictures/foo.jpg
/Users/alex/Downloads/bar.png
/Users/alex/Documents/zig.zog
```

Save the list as plain text in UTF-8 with one path per line. Relative paths start in the folder containing the list. You can also use absolute paths. Keep spaces that are part of a path. Suprenam skips empty lines and reports an error if the list has no paths or a listed item is missing. Each listed folder becomes one row in the editable document. If you drop a `.txt` alongside other items, its own name becomes a row in that selection.

## Edit, review, and rename

1. **Drop your selection.** If Suprenam needs an editor, it opens **Select Editor**. Pick a detected editor and click **Select**.
2. **Edit the names.** Suprenam opens a temporary UTF-8 text document called `Names to Rename.txt`. Each editable row contains a number, a tab, and the complete item name, including any extension. Edit the text after the tab.
3. **Save and close the document.** Suprenam reads the saved list and checks the proposed names. If there are valid changes, **Review Renames** shows the **Original Name** and **New Name** columns.
4. **Click Rename** to apply the batch. Close the review window to discard the proposed changes. The selected files and folders keep their names until you confirm.

### How the editable list works

Items appear in natural order, so `photo9.jpg` comes before `photo10.jpg`. When the selection spans several folders, each group starts with its parent path, with a blank line between groups. The path headings provide context. Suprenam only reads rows that start with a numeric ID followed by a tab.

The following list contains two files. Change both names to swap them.

| Original row | Edited row |
| --- | --- |
| `1` ⇥ `cover.jpg` | `1` ⇥ `back.jpg` |
| `2` ⇥ `back.jpg` | `2` ⇥ `cover.jpg` |

The ⇥ symbol represents the existing tab. Keep it and the number when editing.

- Reorder whole rows freely. Each number still refers to the same original item.
- Leave a row unchanged or delete it to skip that item. Deleting a row leaves the file or folder in place.
- An unknown or repeated numeric ID causes Suprenam to reject the list. Leading zeros still refer to the same ID, so `01` and `1` count as a duplicate.
- Everything after the tab is part of the name, including leading and trailing spaces. Supply a name within the item’s existing parent folder. An empty name, `.`, `..`, slashes, colons, control characters, and names longer than 255 UTF-8 bytes are rejected.

### How Suprenam identifies each item

At selection time Suprenam records the item's original path and its filesystem identity, which consists of the device number and the **inode**. The device number distinguishes volumes, since separate filesystems can assign the same inode number. For a symbolic link, Suprenam records the identity of the link itself.

The numbers in the editor are row IDs assigned for this batch. Each ID maps back to one selected path and identity. Suprenam checks that identity before showing a proposed rename and again before each filesystem move. For instance, if someone replaces `cover.jpg` with a different file while the preview is open, Suprenam detects the mismatch even though the path still exists.

## How Suprenam plans and applies a batch

Suprenam checks the directory contents for each set of sibling renames. Two siblings cannot end up with the same name, and a destination occupied by an item that will stay in place blocks the batch. The collision check treats canonically equivalent Unicode names as equal and accounts for whether the volume distinguishes uppercase and lowercase.

| Changes in the same folder | How Suprenam handles them |
| --- | --- |
| `a.txt` → `b.txt`, `b.txt` → `c.txt`, with `c.txt` free | Moves `b.txt` first to free the name for `a.txt`. |
| `a.txt` ↔ `b.txt` | Gives one file a temporary name, moves the other file into the freed spot, then gives the first file its final name. |
| `a.txt` → `b.txt`, `b.txt` → `c.txt`, `c.txt` → `a.txt` | Breaks the three-file cycle with a temporary name and applies the remaining moves in order. |
| `a.txt` → `b.txt`, with `b.txt` left unchanged | Rejects the batch because the destination remains occupied. |
| `a.txt` → `final.txt` and `b.txt` → `final.txt` | Rejects the batch because both files claim the same destination. |

Temporary names start with `.suprenam-` and contain a UUID. The review shows original and final paths. Suppose you rename `Drafts` to `Published` and `cover.jpg` inside it to `front.jpg`. The review pairs `Drafts/cover.jpg` with `Published/front.jpg`. Suprenam renames the file while `Drafts` still exists, then renames the folder.

Clicking **Rename** checks the directory contents again and builds a fresh plan. If a move fails partway through, or if saving the undo history fails, Suprenam attempts to reverse the completed moves in reverse order. If a reversal fails, Suprenam stops the rollback and reports both errors. Some items may then still have their new names or a temporary name. Inspect the affected folders using the alert details before trying the batch again.

### Rename items tracked by Git

Suprenam uses `git mv` when it can run Git, the file is inside a Git working tree, and the repository already tracks the file. For example, an untracked photo in a Git repository is renamed through the filesystem. The same applies to files outside a repository or when Suprenam cannot find Git.

When Suprenam uses `git mv`, confirming the batch updates the Git index. You can see the staged changes with `git status`. Undo updates the index again when it reverses those moves. You decide when to commit.

## Undo the last batch

Open Suprenam from the Finder without dropping anything onto it. In **Undo Last Batch**, compare **Current Name** and **Restored Name**, then click **Undo Rename**. Suprenam applies the saved moves in reverse order and checks the identity of each item again. For example, if a new file now occupies an original path, Suprenam reports a conflict and leaves that file in place.

### Where undo history lives

Suprenam Mac keeps one batch in `~/Library/Application Support/Suprenam Mac/history.json`. To find it in the Finder, press <kbd>⌘</kbd><kbd>⇧</kbd><kbd>G</kbd> and enter `~/Library/Application Support/Suprenam Mac`.

The JSON file records the original and final paths shown in the review, the exact sequence of moves including temporary names, and the identities used to verify the items. In Suprenam Mac, this file serves as the undo record. The original Python app kept its own `log.txt`. The current app reports batch and rollback failures in alerts and writes `history.json` only after all moves succeed. After an interrupted or partly rolled-back batch, the file can still describe an earlier operation.

A successful rename replaces the previous undo record. A successful undo records the inverse batch, so you can reopen Suprenam and use **Undo Rename** again to reapply it. Closing a preview or making no changes leaves the prior history available.

## Change your text editor

Open Suprenam without dropping anything onto it. If **Undo Last Batch** appears, click **Select Editor…**. If there is no batch to undo, the chooser opens directly. Pick an editor and click **Select**. Suprenam saves this choice in macOS app preferences.

Suprenam can detect TextEdit, Visual Studio Code, VSCodium, Cursor, Sublime Text, BBEdit, TextMate, Nova, and MacVim.

## Credits

Aristide Grange and Alexandre Perlmutter wrote the [original Suprenam](https://github.com/poponealex/suprenam) in Python as a cross-platform app. Suprenam Mac was vibe-ported to Swift with a native AppKit interface and runs exclusively on macOS.

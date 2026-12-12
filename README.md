# Suprenam Mac

Suprenam Mac renames batches of files and folders using your text editor. Drop a Finder selection onto the app, edit the names with your editor’s search and replace, regular expressions, or multiple cursors, then review the proposed changes before applying them.

## Install Suprenam

Suprenam Mac runs on macOS 14 or later and uses the system frameworks. A prebuilt version is available [here](https://github.com/laowantong/suprenam_mac/releases). Download the app archive, unzip it, and copy `Suprenam-Mac.app` to **Applications**.

To compile or run the tests from a source checkout, follow the [build instructions](DEVELOPMENT.md).

Open **Applications** in the Finder. Hold <kbd>⌘</kbd> and drag **Suprenam-Mac.app** onto the Finder toolbar. Release the app when the other toolbar items make room for it. From then on, you can drop files and folders onto that toolbar icon.

## How it works

- Suprenam starts by determining the items to rename. They can be provided:
  - directly, as a batch of **several files of folders**;
  - semi-directly, as a **single folder**: this folder will be renamed, along with all its children (both visible and hidden);
  - indirectly, as a **single text file** (mandatory suffix: `.txt`) containing the items to rename (one path by line). Relative paths start in the parent of this text file. Note that a single non-text file will be treated as in the first case.
- Suprenam retrieves the filesystem identity of each item to be renamed. It consists of the device number and the [**inode**](https://en.wikipedia.org/wiki/Inode) of the item. The device number distinguishes volumes, since separate filesystems can assign the same inode number. For a symbolic link, Suprenam records the identity of the link itself.
- It creates a temporary TSV file associating each identifier with its name. In case all items are siblings (i.e., have the same parent), the list is flat ; otherwise, a group is created for each parent.
- Note that the list is sorted in “natural order” (e.g., _foobar9_ before _foobar10_, and _[cote, coteau, crottez, crotté, côte, côté]_ as _[cote, côte, côté, coteau, crotté, crottez]_).Dropping a single `.txt` file is equivalent to dropping the items whose paths it lists. With absolute paths, you can save `batch.txt` anywhere and include items from different folders. For example, dropping a list with these three lines selects `foo.jpg`, `bar.png`, and `zig.zog` just as if you had dropped all three together.
- It opens this list in your selected text editor.
- When you are done with the renaming, save and close the document.
- Suprenam reads the saved list and checks the proposed names. If there are valid changes, **Review Renames** shows the **Original Name** and **New Name** columns.
- **Click Rename** to apply the batch. Close the review window to discard the proposed changes.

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

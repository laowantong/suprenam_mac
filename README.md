# Suprenam Mac

Suprenam is a batch renaming utility that works with your favorite text editor. Drop files or folders onto the app, edit their names with search and replace, regular expressions, or multiple cursors, then review the changes before applying them.

## Install Suprenam

Suprenam Mac requires macOS 14 or later. If a prebuilt version is available on the GitHub Releases page, download and unzip it, then copy `Suprenam-Mac.app` to **Applications**. To build the app from source, see [Development](DEVELOPMENT.md).

To keep Suprenam close at hand, hold <kbd>⌘</kbd> and drag the app from **Applications** onto the Finder toolbar. You can then drop a Finder selection onto the toolbar icon.

## Rename files and folders

1. **Drop your selection onto Suprenam.** Use the Finder toolbar icon or the app itself. If you haven’t picked an editor yet, Suprenam asks you to choose one from the supported editors it finds on your Mac.
2. **Edit the list of names.** Suprenam opens a temporary text document. Each editable line starts with a number and a tab. Change the name after the tab and keep the number and tab intact. The extension is part of the name, so keep it if you want the file type to stay the same.
3. **Save and close the document.** Suprenam reads the saved list and opens **Review Renames**.
4. **Review and confirm.** Compare **Original Name** and **New Name**. Click **Rename** to apply the whole batch. Close the window to discard the proposed changes. The items keep their original names until you confirm.

### What gets included

| What you drop | What appears in the list |
| --- | --- |
| A selection of several files or folders | The selected items. |
| One ordinary folder | The folder and its immediate children, including hidden items. Subfolders appear as single items. |
| One file, including a `.txt` file | The file itself. |
| One macOS package or symbolic link | The package or link itself. |

### How to edit the list

Names are sorted in natural order, so `photo9.jpg` comes before `photo10.jpg`. Items from different folders appear under their respective folder paths. The folder paths are headings you can use for reference.

You can reorder numbered lines or delete any lines you want to skip. The numbers identify the original items, so reuse each number at most once. An unknown or repeated number prevents the batch from proceeding.

For example, to swap the names of two photos, change the text on each line after the tab.

| Line number | Original name | Name to enter |
| --- | --- | --- |
| 1 | `cover.jpg` | `back.jpg` |
| 2 | `back.jpg` | `cover.jpg` |

Suprenam can resolve swaps, chains, and cycles by using intermediate names. It checks for invalid names and collisions, including names already taken by items you’re leaving in place. If an error interrupts a batch, Suprenam tries to reverse the steps already completed and reports any rollback failure.

## Rename files tracked by Git

When Git is available, Suprenam uses `git mv` for tracked files. Confirming a rename updates the Git index, so the change is staged and appears in `git status`. Undoing the batch updates the index again. Suprenam leaves the commit up to you.

## Undo the last batch

Double-click Suprenam in the Finder without dropping anything on it. In **Undo Last Batch**, compare **Current Name** and **Restored Name**, then click **Undo Rename**. Suprenam remembers one batch. Undoing it makes the reverse operation the latest batch, so you can reopen Suprenam and apply it again. A cancelled preview leaves the previous undo history available.

## Change your text editor

Open Suprenam without dropping any items. If there’s a batch to undo, click **Select Editor…** at the bottom of **Undo Last Batch**. If there’s no batch to undo, the editor chooser opens directly. Select an installed editor and click **Select**.

Suprenam can detect TextEdit, Visual Studio Code, VSCodium, Cursor, Sublime Text, BBEdit, TextMate, Nova, and MacVim.

## Credits

Aristide Grange and Alexandre Perlmutter wrote the [original Suprenam](https://github.com/poponealex/suprenam) in Python as a cross-platform app. Suprenam Mac was vibe-ported to Swift with a native AppKit interface and runs exclusively on macOS.

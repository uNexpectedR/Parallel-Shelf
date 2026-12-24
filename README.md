# Parallel Shelf

A public library in [Logos Basecamp](https://github.com/logos-co/logos-basecamp). You add books you have the right to share, and anyone else with Parallel Shelf can open and keep them. There is no account and no central server: books travel between people's computers over Logos Storage and Logos Delivery.

![Parallel Shelf: Your Shelf on the left, Parallel Shelf on the right](docs/shelf.png)

There are two shelves:

- **Your Shelf** (left): books you added, and books you kept from other people.
- **Parallel Shelf** (right): books other people share.

**Contents:** [What's new](#whats-new-in-0317) · [Install](#install) · [Use](#use) · [What gets shared](#what-gets-shared) · [Limits](#limits) · [Troubleshooting](#troubleshooting) · [Build and test](#build-and-test) · [License](#license)

## What's new in 0.3.17

- **Private downloads** through the Logos mixnet, so nobody can easily tell who asked for a book. See [Download](#download).

In 0.3.16:

- **Both shelves show right away at start.** The books you last heard from others are saved, so you no longer wait for Delivery to see them. A note at the foot of Parallel Shelf says when newer ones are still on their way.
- **Quicker, sharper covers**, drawn once at the size a card shows them and then saved.
- **Up to 20,000 books** on a shelf instead of 2,000.
- **Logos fonts and buttons.**

Every version is in [CHANGELOG.md](CHANGELOG.md).

## Install

You need **Logos Basecamp 0.4.1 or newer**.

| Computer | Works |
| --- | --- |
| Mac with Apple Silicon (M1 or newer) | Yes |
| Linux, Intel/AMD or ARM (64-bit) | Yes |
| Mac with Intel, Windows | No package yet |

1. Open Basecamp. Go to **Settings → Repositories**.
2. Add this catalog:

   ```
   https://raw.githubusercontent.com/uNexpectedR/Parallel-Shelf/main/logos-repo.json
   ```

3. Leave the built-in Logos repository on. Parallel Shelf needs Logos Storage and Logos Delivery from it.
4. In Package Manager, install **Parallel Shelf**. Accept **Parallel Shelf Core** and the other packages it asks for.
5. Open it from your apps. Restart Basecamp if it does not appear yet.

## Use

### Add a book

<img src="docs/add.png" alt="The Add to the shelf window" width="420">

1. Click **Add a book**.
2. Choose a PDF, EPUB, TXT or MD file, or drop one on the window.
3. Check the title and author. They are filled in from the file when it has them.
4. Click **Share**.

The book goes on Your Shelf, and other people see it on Parallel Shelf. Only add work you have the right to share.

**More ways to add** takes a file path, a Logos name (LNS), or a content ID.

#### Drop folder

Add books from the command line: put them in one folder, and they are added and shared by themselves while Parallel Shelf is open. It is made for a computer that is always on, for example one you reach over SSH.

1. Make the folder `Parallel Shelf Drop` in your home folder. Over SSH: `ssh mini 'mkdir -p "Parallel Shelf Drop"'`. In these examples `mini` stands for the name or address of that computer.
2. In Parallel Shelf on that computer, open the **Dashboard** and click **Turn on** under **Drop folder**. You do this once, at its screen or over screen sharing. You see every book in the folder with the title and author its file gives. Correct them where needed, untick what you don't want to share, and click **Share**. A file without a title is named after the file.
3. Copy more books into the folder, for example with `scp book.epub "mini:Parallel Shelf Drop/"`.

A later book is added by itself about a minute after its file stops changing. Tick **Ask me before sharing books I put in later** to see those in the list first too. Everyone can get what is shared. The Dashboard shows how many were added and which were skipped.

Taking a file out of the folder does not stop sharing it. Use **Stop sharing** for that, or **Select** in the Dashboard to stop many books together.

### Find a free book

**Public Domain Books** searches public-domain books on Project Gutenberg and the Internet Archive by title or author, and finds open-access papers by DOI. What you pick fills in the **Add to the shelf** window, so you can check it before you share it.

These books are in the public domain in the USA. Check the law where you live.

### Open and read

<img src="docs/reader.png" alt="The reader, open on a page of Pride and Prejudice" width="560">

Click a book to read it. EPUB books have a chapter list and page numbers for the whole book. You can change the text size in EPUB, TXT and MD books, and zoom in on PDFs.

| Key | What it does |
| --- | --- |
| `→`, `Page Down` or `Space` | Next page |
| `←`, `Page Up` or `Shift`+`Space` | Previous page |
| `↑` `↓` | Scroll |
| `Home` `End` | First or last page |
| `Ctrl`/`Cmd` with `+` or `−` | Text size (EPUB, TXT and MD) |
| `Esc` | Leave full screen, or close the book |

### Keep

**Opening or downloading someone's book also keeps it.** It moves to Your Shelf with a green **kept** tag, a copy stays on your computer, and your computer helps share it (not if you got it with a [private download](#download)). That is how a book stays available when the person who added it is offline.

To undo it, open the book and click **Remove from my shelf**. The book goes back to Parallel Shelf.

### Download

**Download** saves a copy to `Downloads/Parallel Shelf/`. It never overwrites a file that is already there. When the book is not on your computer yet, it asks how to fetch it:

- **Normal** takes seconds. The people who share the book can see that your computer asked for it, and your computer then helps share it.
- **Private** goes through the Logos mixnet, a chain of other computers, so nobody can easily tell that you asked for it. Allow a few minutes; you can use the app meanwhile. It says how far it is and why it waits, and explains how the mixnet works. Your computer does not share the book on.

Opening a book fetches it the normal way. To get one privately, point at it on Parallel Shelf and click **Private download** instead of opening it. Only the download is hidden: covers and book lists still come the direct way, and books you share yourself stay visible to everyone.

When a book has no cover, or only a small one, Parallel Shelf fetches small books by itself to draw one. It does not offer them to others, and it stops doing this once you have used **Private**.

### Edit

Open a book you added and click **Edit** to change its title and author. The change shows only on your computer; other people still see the title it was shared with.

### Stop sharing

Open a book you added and click **Stop sharing**, or use the Dashboard. Your computer stops offering the file and sends a signed message, so other people's apps hide the book. If someone kept a copy, they keep sharing it, and others can still get it. Copies people already downloaded stay with them.

### Dashboard

<img src="docs/dashboard.png" alt="The Dashboard, listing your books and other people's" width="560">

**Dashboard**, in the bar at the bottom, lists your books and other people's with their state. Its **Logs** tab has a log you can search and copy.

## What gets shared

When you share or keep a book, these go out to everyone over **Logos Delivery**:

- its title and author
- its content ID (the address that finds the file)
- its size, its file type and when you added it
- a small cover picture, if it has one
- your public signing key, and signatures made with it

Your computer serves the file itself over **Logos Storage** for as long as you share it. Your name, the name the file has on your computer, files you did not share, and anything else on your computer are not sent. (Books you shared with version 0.3.17 or older keep the file name they went out with.)

Logos Storage deletes every file after 30 days. Parallel Shelf puts the books you share or keep in again before that, under the same address, so they stay available. It does this by itself while Parallel Shelf is open in Basecamp, one book at a time. If it was closed for longer, it puts the missing ones back the next time you open it. That also goes for a computer that only shares: open Parallel Shelf there once after Basecamp starts, and leave it open.

A few features contact a website directly, and only when you use them:

| When you | Parallel Shelf contacts |
| --- | --- |
| Search or get a Project Gutenberg book | `gutenberg.org` |
| Look up a paper by DOI | `openalex.org`, then the site that hosts the PDF |
| Add a book stored on the Logos chain | `testnet.lez.logos.co` |

Your signing key is made on your computer from its secure random source. It stays in Basecamp's data folder, next to your shelf and saved covers.

## Limits

| | |
| --- | --- |
| Books on a shelf | 20,000 |
| EPUB file | 70 MB |
| TXT or MD file from someone else | 4 MB |
| Book from Project Gutenberg, or paper by DOI | 300 MB |
| Title, and author | 80 characters each |

Audiobooks cannot be played in Basecamp yet. If someone shares one, you can download it.

## Troubleshooting

- **The app does not appear after install.** Restart Basecamp.
- **"Couldn't load app".** Quit Basecamp fully and open it again. If it persists, reinstall Parallel Shelf from Package Manager.
- **"Waiting for Delivery…"** You are looking at last time's books while Logos Delivery connects. New ones appear by themselves.
- **"Delivery is not running" or "Could not get new books".** Tap the note, or click **Retry**.
- **A book says it is being fetched.** Logos Storage is still starting. The book opens by itself once Storage is ready.
- **A book will not open.** Probably nobody who has it is online right now. Try again later.
- **A book shows only its title.** It was shared without a cover. It still opens.
- **Something else.** Open **Dashboard → Logs**, copy the log, and add it to [a new issue](https://github.com/uNexpectedR/Parallel-Shelf/issues).

## Build and test

Parallel Shelf is two packages:

| Package | Folder | What it does |
| --- | --- | --- |
| `parallel_shelf` | `src/qml` | The app you see, in QML |
| `parallel_shelf_core` | `core` | Reads files, draws covers and pages, and fetches free books, in C++ |

Build both with [Nix](https://nixos.org/download/). Each command makes an `.lgx` package for the computer you run it on:

```bash
nix build '.#lgx-portable' -o result-view
```

```bash
nix build '.#core-lgx-portable' -o result-core
```

Run the tests:

```bash
node --test
```

```bash
tests/run-ui.sh
```

The first runs the catalog and package tests and needs only Node. The second runs the C++ and screen tests and needs Qt 6.5 or newer (6.8 recommended), a C++ compiler and Poppler. [tests.yml](.github/workflows/tests.yml) shows the full setup on Ubuntu.

To measure speed with a big shelf, run `tests/run-bench.sh 10000`.

## License

[Apache 2.0](LICENSE).

The bundled fonts, Public Sans and Fira Code, are under the SIL Open Font License. Their licenses are in [src/qml/fonts](src/qml/fonts).

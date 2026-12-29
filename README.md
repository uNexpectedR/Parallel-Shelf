# Parallel Shelf

A public library in [Logos Basecamp](https://github.com/logos-co/logos-basecamp). You add books you have the right to share, and anyone else with Parallel Shelf can open and keep them. There is no account and no central server: books travel between people's computers over Logos Storage and Logos Delivery.

![The room of Parallel Shelf: bookcases, a desk with three computers, and Bagira the cat](docs/room.png)

There are two shelves:

- **Your Shelf**: books you added, and books you kept from other people.
- **Parallel Shelf**: books other people share.

> **The Shelf moved to another network.** Versions up to 0.4.3 meet on `logos.dev`. Version 0.4.4 and newer meet on `logos.test`, where Chat is too, so both work in the same Basecamp.
>
> - **Update when it comes out.** Older and newer versions do not see each other's new books.
> - **Your own books stay on your computer**, and the new version shares them again by itself. Leave Basecamp open for a while after the update: a new node may need about ten minutes before others see its books.
> - **Requests and shared drawings are not sent again by themselves.** If you still need a book, put your request up again. Likes and dart scores follow on their own within about ten days.

**Contents:** [What's new](#whats-new) · [Install](#install) · [The room](#the-room) · [Use](#use) · [What gets shared](#what-gets-shared) · [Limits](#limits) · [Troubleshooting](#troubleshooting) · [Build and test](#build-and-test) · [License](#license)

## What's new

**Bagira - The Guardian of the Parallel Shelf Multiverse**, version 0.4.4

- **One network with Chat:** Delivery now starts on `logos.test` and asks the Stores of whichever network the node is on.
- **Static view without a graphics card:** Basecamp without a GPU now opens in Static view with the same places, cards and reader.
- **[Bagira](#the-room):** the cat who guards the shelf. She shows you around, recommends books, plays darts and basketball with you, and teaches you to draw.
- **[Her English voice](#the-room):** recorded lines that come with the app, the same on every computer.
- **Look inside first:** a book from another reader shows its cover, its size and how it begins, and then you keep it or not.
- **[The room](#the-room):** your library as a place. Books stand on the shelves, and computers on the desk find new ones.
- **Three ways to see it:** a still picture, the room itself, or an optional [3D view](#three-views) in its own window.
- **[Another copy](#available-books):** a book that cannot be fetched offers a copy somebody else shares.
- **[Private covers](#covers-and-privacy):** with the **Privacy** switch on, small covers come in packs through the mixnet, and no single cover is fetched.
- **[Papers by name](#find-a-free-book):** the computer on the desk finds open-access papers by title or author. The Internet Archive and Parallel Wiki are there too.
- **[A calmer reader](#open-and-read):** a screen like the room's computers, a bigger light page, and a line that shows how far you are.
- **Serbian:** the whole app in English or Serbian, with a switch.
- **Shared books stay available** when the first sharer is offline: whoever keeps a book passes on its cover too.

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

## The room

![The doorway of the room, with its menu and Bagira](docs/room-doorway.png)

Parallel Shelf opens in the doorway of a room. Choose a place from the list, or click **Walk around** and go there yourself.

| Place | What it is for |
| --- | --- |
| Parallel Shelf, Your Shelf, Reading Shelf | The books: other people's, yours, and the ones you marked for reading |
| Get books | Project Gutenberg, the Internet Archive and open-access papers |
| Parallel Wiki | [parallelwiki.org](https://parallelwiki.org), read inside the room |
| System | This machine's own Logos blockchain node, the list of your books, and the log |
| The hatch | Books you asked for arrive here |
| Requests | A board for notes: ask other readers for a book |
| The Art | The easel and the pictures by the door open one page: paint freely, follow a lesson in **Learn to draw**, and see the pictures readers shared |
| The most liked picture | The picture most readers like |
| Darts, Bagira's hoop | Play alone or against Bagira. A finished game of 501 can go on the leaderboard, and a game of darts won from Bagira can be claimed as an NFT |
| Privacy switch, Party switch | [Privacy](#covers-and-privacy), and music with lights |

**Bagira** is the cat. She gives a tour, recommends books from your shelves, plays with wool, and takes a treat. Her English lines are recorded and come with the app; only what has a title or a number in it is said by your computer's own voice. In Serbian she has a recorded voice as well, an optional download of 34 MB. Press `M` to mute every sound.

| Key | What it does in the room |
| --- | --- |
| `W` `A` `S` `D`, and the mouse | Walk and look |
| `E` | Use what you look at |
| `1`–`5` | Go to a place |
| `G`, `F` | Throw the wool, throw a treat |
| `Shift`, `Space` | Walk slowly, jump |
| `−` `+` | How fast you look around |
| `M` | Mute every sound, or turn them on again |
| `V` | Choose the view, also while you walk |
| `Esc` | Back, or close |

### Three views

Choose one on the right of the doorway, under **View**. The choice is kept.

- **Static view:** a picture of each place, with everything still there to click. It is what you see first, and the lightest.
- **Room view:** the room itself, drawn as you walk.
- **3D view:** the room in a window of its own, where walking is smoothest. It is an optional download for Macs with Apple Silicon: 141 MB, 233 MB on the disk. What you choose there opens in Parallel Shelf.

### Without the room

<img src="docs/shelf.png" alt="The two bookcases: Your Shelf on the left, Parallel Shelf on the right" width="560">

Where Basecamp has no graphics card to use, the app stays in the still picture (**Static view**). Everything about books works there too; walking around, Bagira's tour, her wool and basketball need the room itself.

### Language

**Srpski** in the doorway puts the app into Serbian, and **English** puts it back. Titles of books are never translated.

## Use

### Add a book

<img src="docs/add.png" alt="The Add to the shelf window" width="420">

1. Click **Add a book** at **Your Shelf**.
2. Choose a PDF, EPUB, TXT or MD file, or drop one on the window.
3. Check the title and author. They are filled in from the file when it has them.
4. Click **Share**.

The book goes on Your Shelf, and other people see it on Parallel Shelf. Only add work you have the right to share.

**More ways to add** takes a file path, an LNS name, or a CID from Logos Storage or LEZ (Logos Execution Zone).

#### Drop folder

Add books from the command line: put them in one folder, and they are added and shared by themselves while Parallel Shelf is open. It is made for a computer that is always on, for example one you reach over SSH.

1. Make the folder `Parallel Shelf Drop` in your home folder. Over SSH: `ssh mini 'mkdir -p "Parallel Shelf Drop"'`. In these examples `mini` stands for the name or address of that computer.
2. In Parallel Shelf on that computer, open the **List of Books**, go to **Settings** and click **Turn on** under **Drop folder**. You do this once, at its screen or over screen sharing. You see every book in the folder with the title and author its file gives. Correct them where needed, untick what you don't want to share, and click **Share**. A file without a title is named after the file.
3. Copy more books into the folder, for example with `scp book.epub "mini:Parallel Shelf Drop/"`.

A later book is added by itself about a minute after its file stops changing. Tick **Ask me before sharing books I put in later** to see those in the list first too. Everyone can get what is shared. The List of Books shows how many were added and which were skipped.

Taking a file out of the folder does not stop sharing it. Use **Stop sharing** for that, or **Select** in the List of Books to stop many books together.

### Find a free book

<img src="docs/room-get-books.png" alt="The Get books computer, with Project Gutenberg open" width="560">

The **Get books** computer searches Project Gutenberg, the Internet Archive and open-access papers by title or author, and suggests a few well-known works to start with. Papers can be found by DOI too. On the bookcases, **Public Domain Books** does this, with papers by DOI only. Everything comes straight from the web, not through Logos. What you pick fills in the **Add to the shelf** window, so you can check it before you share it.

Most of these books are in the public domain in the USA. Check the law where you live.

### Available books

A book on Parallel Shelf can be opened when somebody who has it is online. If a book cannot be fetched and somebody else shares another copy, the app offers you that one.

On the bookcases, **Available** shows which books can be opened right now: Parallel Shelf looks for them a few at a time, the ones on screen first. A book not found after 20 seconds is marked so until the search is done. With the privacy switch on, the question goes through the mixnet and takes longer.

### Open and read

<img src="docs/reader.png" alt="The reader, open on a page of Pride and Prejudice" width="560">

Click a book to read it. EPUB books have a chapter list and page numbers for the whole book. You can change the text size in EPUB, TXT and MD books, and zoom in on PDFs. **Night** makes the page of an EPUB, TXT or MD book dark. The yellow line over the page shows how far into the book you are. Click the page number to go to another page.

| Key | What it does |
| --- | --- |
| `→`, `Page Down` or `Space` | Next page |
| `←`, `Page Up` or `Shift`+`Space` | Previous page |
| `↑` `↓` | Scroll |
| `Home` `End` | First or last page |
| `Ctrl`/`Cmd` with `+` or `−` | Text size (EPUB, TXT and MD) |
| `Esc` | Leave full screen, or close the book |

### Keep

**Opening or downloading someone's book also keeps it.** It moves to Your Shelf, a copy stays on your computer, and your computer helps share it (not if you got it with a [private download](#download)). That is how a book stays available when the person who added it is offline.

To undo it, open the book and click **Remove from my shelf**. The book goes back to Parallel Shelf. Your computer stops offering it to others. The copy you downloaded stays on your computer; opening it puts it on Your Shelf again.

### Download

When a book is not on your computer yet, the room asks how to fetch it, and it arrives in the hatch under the desk. There are two ways:

- **Directly** (**Normal** on the bookcases) is the fastest. The computers that send you the book can see that your computer asked for it, and your computer then helps share it.
- **Through the mixnet** (**Private** on the bookcases) it passes several relays in a row, so it is hard to tell that you asked for it, even for the computer that sends it. Allow a few minutes; you can use the app meanwhile. It says how far it is and why it waits, and explains how the mixnet works. Your computer does not share the book on.

**Save a copy** (**Download** in the reader and on the bookcases) puts the file in `Downloads/Parallel Shelf/`. It never overwrites a file that is already there.

On the bookcases, opening a book fetches it directly. To get one privately there, point at it and click **Private download** instead of opening it. Only the download is hidden: book lists still come the direct way, and books you share yourself stay visible to everyone.

### Covers and privacy

The **Privacy** switch, in the doorway, by the door of the room and in the List of Books under **Settings**, is about covers. Whoever sends you a cover can see your address. It is off until you switch it on (if you used an earlier version and never touched it, it stays on). With it on, no single cover is fetched: small covers come in packs of up to 100 through the mixnet, and until then you see a card with the title. When you share a book on, its small cover goes along in a pack of your own, so it stays available when the first sharer is offline. If the mixnet is switched off in Logos Storage on your computer (its setting `mix-enabled`), the List of Books and the download question say so. Off, covers and packs are fetched the direct way. A whole book is never fetched just for its cover.

### Edit

Open a book you added and click **Edit** to change its title and author. The change shows only on your computer; other people still see the title it was shared with.

### Stop sharing

Open a book you added and click **Stop sharing**, or use the List of Books. Your computer stops offering the file and sends a signed message, so other people's apps hide the book. People who already have a copy keep it, but others no longer see the book on Parallel Shelf. A book that is on LEZ stays on LEZ.

### List of Books

<img src="docs/dashboard.png" alt="The List of Books, with your books and other people's" width="560">

**List of Books**, on the card of the desk, lists your books and other people's with their state. On the bookcases it is in the bar at the bottom. Its **Log** tab has a log you can search and copy.

## What gets shared

When you share or keep a book, these go out to everyone over **Logos Delivery**:

- its title and author
- its content ID (the address that finds the file)
- its size, its file type and when you added it
- a small cover picture, if it has one
- your public signing key, and signatures made with it

Your computer serves the file itself over **Logos Storage** for as long as you share it. Your name, the file's name on your computer, files you did not share, and anything else on your computer are not sent. Books shared with 0.3.17 or older keep the file name they went out with.

In the room you can also send a note on the requests board, a picture you painted, a like for a picture, or a finished game of darts with a name you type. Each goes out only when you choose to share it. Notes, pictures and likes carry no name and no key, and you can take each of them back.

**The NFT for beating Bagira** is claimed in another Basecamp app, Logos Pioneers, and only when you press **Claim an NFT** on the card under the dartboard (Static view and Room view). Shelf hands it the darts of that game and the time. Pioneers shows the cost in testnet LEZ and asks before it pays, and then stores that record on LEZ, where it is public and cannot be taken back. A referee counts the darts again before it prints the NFT, one for each account. It cannot see that you threw them: like the leaderboard, this goes on your word.

Logos Storage deletes a file after 30 days. While Parallel Shelf is open, it puts the books you share or keep in again before that, under the same address. If it was closed for longer, it does so the next time you open it. On a computer that only shares, open Parallel Shelf once after Basecamp starts and leave it open.

A few features contact a website directly, and only when you use them:

| When you | Parallel Shelf contacts |
| --- | --- |
| Search or get a Project Gutenberg book | `gutenberg.org` |
| Search or get a book from the Internet Archive | `archive.org` |
| Look for a paper by title, author or DOI | `openalex.org`, then the site that hosts the PDF |
| Read the wiki in the room | `parallelwiki.org` |
| Download the 3D view or Bagira's Serbian voice | `github.com`, where this repository's releases are |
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
- **A book will not open.** Probably nobody who has it is online. Try again later.
- **A book shows only its title.** It was shared without a cover. It still opens.
- **The room is slow.** Choose **Static view** under **View**, or on a Mac with Apple Silicon the 3D view.
- **The 3D view or the Serbian voice does not download.** The message says why. Try again; it starts from the beginning. The voice can also be put into your Downloads folder by hand, as `bagira-serbian-voice.zip`, before you choose Serbian again.
- **Something else.** Open **List of Books → Log**, copy the log, and add it to [a new issue](https://github.com/uNexpectedR/Parallel-Shelf/issues).

## Build and test

Parallel Shelf is two packages:

| Package | Folder | What it does |
| --- | --- | --- |
| `parallel_shelf` | `src/qml` | The app you see, in QML |
| `parallel_shelf_core` | `core` | Reads files, draws covers and pages, plays sounds, and fetches from the web, in C++ |

The 3D view is a third part and not a package: [room-window](room-window) has its source and says how it is packed.

The room is drawn by one shader. Its source is in [shader](shader), and `shader/build.sh` compiles it into `src/qml/room`.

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

The bundled fonts, Public Sans and Fira Code, are under the SIL Open Font License. Their licenses are in [src/qml/fonts](src/qml/fonts). The icons of the wiki pages are [Phosphor](https://phosphoricons.com) icons under the [MIT License](src/qml/room/Phosphor-MIT.txt). The 3D view is drawn by [Godot](https://godotengine.org), under the MIT License; [its licences](room-window/GODOT-LICENSES.txt) come with the download. The recordings of the cat are from "Cat Purr & Meow" by Kerzoven (opengameart.org), CC0. Her recorded English lines were made with the text-to-speech model [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) (Apache 2.0) and are played through the [Opus](https://opus-codec.org) codec (BSD license); [the credits](core/voice/CREDITS.txt) come with them. Her recorded Serbian lines, an optional extra in a file of their own, were made with the text-to-speech model "Serbian StyleTTS2-76M" by Viktor Skliznev (Apache 2.0; StyleTTS2 is under the MIT License), trained on recordings by daremc86 (CC BY 4.0); the voice is no real person's. The same credits are in that file.

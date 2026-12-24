# Changelog

What changed in each version of Parallel Shelf, newest first.

## Next

- **Drop folder.** For a computer that is always on: turn it on in the Dashboard, and the books you put in the folder "Parallel Shelf Drop" in your home folder are added and shared, also when you copy them there over SSH. First you see a list of what is in it, with the title and author of each book, to correct or leave out; nothing is shared before you say so. Later books are shared by themselves, or wait in the list if you tick **Ask me before sharing books I put in later**. A file is added once it has not changed for a minute. Books already on your shelf, books you took off and shortcuts are skipped, and the Dashboard says which. Your files are never moved or changed.
- **Stop sharing many books together.** Click **Select** in the Dashboard, tick the books or **Select all**, and stop them in one go. It takes about a second per book, and you can keep the rest while it runs.
- **You see all books of somebody who shares many.** A message carries 50 books, and the rest was never fetched.
- **Books you stopped sharing are remembered longer.** The app remembers the last 5,000 instead of 500.
- **Shared books stay available.** Logos Storage deletes every file 30 days after it came in, also one you still share. Now the books you share or keep, their covers and your book list are put in again after 20 days, under the same address, while Parallel Shelf is open. Books that are already gone come back the same way.
- **The name of your file stays with you.** A shared book went out under the name its file has on your computer. Now that name is made from the book's contents, and downloads are named after the title. The same file has the same address, whoever shares it. Books you already share keep their old name and address.
- **Many books of your own open quickly.** 2,000 of them stopped the window for more than 20 seconds at the start; now it is under 2.

## 0.3.17

- **Private downloads.** **Download** now asks how when the book is not on your computer yet, and says what each way does. **Normal** works as before. **Private** goes through the Logos mixnet, a chain of other computers, so nobody can easily tell who asked for the book. It takes minutes instead of seconds; the app says how long, how far it is and why it waits, with short facts about how the mixnet works, and you can use it meanwhile. Point at a book on Parallel Shelf to find **Private download** before you open it, because opening a book fetches it the normal way.
- **A private book is not shared on.** Your computer never offers it to others, also not after a restart, and the list it sends does not show that you have it. If the download breaks off, it goes on from where it was.

## 0.3.16

- **Both shelves show right away at start.** Parallel Shelf used to stay empty until Delivery had connected and the Store had answered. The books you heard from others are now saved, and the next start shows them at once; new ones are added when the Store answers. Books that were taken back or hidden in the meantime do not show. Until the new list arrives, a note at the foot of Parallel Shelf says it is showing last time's books and waiting for Delivery; if Delivery is not running, tap the note to try again.
- **A book you ask for too early says so.** Opening or downloading a book before Logos Storage is up says it is being fetched, and it goes ahead by itself once Storage is ready. Before, opening waited without a word and a download failed.
- **Covers are quicker and smaller.** The core draws a cover at the size a card shows it, not as a full page, and saves it itself. Saved covers are read in one go, and your own books use the cover saved here instead of being drawn again at every start.
- **PDF pages and covers are drawn much faster.** Most of the time went into packing the finished picture as tightly as possible: up to 5 seconds for a page that is drawn in a tenth of a second. It is packed lightly now, so a page takes about 0.1 to 0.2 seconds.
- **The next PDF page is ready before you turn to it.** It is drawn while you read the one before.
- **The first page after an install no longer waits so long.** macOS checks a new program the first time it runs, about 10 seconds for the one that draws pages. That now starts when the app opens, not when you open a book.
- **Turning many PDF pages quickly no longer gets stuck.** Every page you passed was drawn before the one you stopped on. Now they are skipped.
- **Room for many more books.** A shelf holds up to 20,000 books instead of 2,000. Cards far off screen are let go and come back when you scroll to them, a list that brings nothing new is skipped at once, and only what changed is updated.
- **No more freezes from signature checks.** Every signed book in every announcement used to be checked, about a quarter of a second each. A signature is now checked only when someone takes a book back, which is the only time it matters.
- **Covers that arrive late reach the right book.** When several covers came in on a second try, only the last one was announced, so the other cards kept waiting.
- **No more half or scrambled covers and books.** Logos Storage can hand over a file with pieces missing, and the app took it as it was. Now the size has to match what Storage says; a damaged cover is fetched again by itself, also one that is already on your disk, and a damaged book says so instead of being reported as saved.
- **A rare crash is gone.** In Basecamp, the app could crash, or a cover or page could never arrive, when nine or more of them were being drawn at the same time. The cause is a fault in the version of Qt that Basecamp comes with; Parallel Shelf no longer does what sets it off.
- **No more near-empty pages in EPUB books.** A long paragraph that did not fit under a chapter title moved to the next page as a whole and left the title alone. Now it starts on the same page and goes on on the next one, and a heading always stays with its text. Books have fewer pages.
- **Text size in TXT and MD books.** **A−** and **A+** change it, as in an EPUB. The zoom buttons that were there did nothing.
- **Logos fonts and buttons.** Text is in Public Sans and the logs in Fira Code, the fonts Logos uses; both come with the app. Headings stay in Georgia. Buttons have the shape and orange of the Logos design system.
- Less work on disk: files that did not change are not written again.
- The file that remembers where downloaded books are is read back at start. It never was, so it could not help when settings were lost, and it was written again at every start.
- Unused code was removed.

## 0.3.15

- **Every opened book can stay in memory.** 0.3.14 held at most 8 books in memory and quietly refused the 9th and every one after it. Now books opened here are always kept, up to 600 MB in all; when that fills up, the book you used longest ago is let go first (it is still on disk). A book whose file has gone opens from its memory copy instead of downloading it again. Downloads still in progress have their own small limit. The Dashboard log says when a copy is let go or refused.
- **The app's own copies of shared books are limited too.** The view kept a whole copy of every book you shared until you quit. Now those copies stay under a budget, and the oldest are let go first.
- **Your books always show on Your Shelf.** A book you shared or kept could be hidden until a background file check answered, and stayed hidden if the check failed, which also hid its **Stop sharing** button.
- **Books with no cover picture show again.** Since 0.3.9 a book that arrived without any cover (for example a TXT book, or an EPUB shared without one) was hidden from everyone else, and the person sharing it was told it was "already on the shelf". It now shows with its title card, and can get its cover from the file once it is on screen.
- **Announcements no longer get stuck after opening a book.** After a PDF or text book opened, the app held back every announcement of your shelf until you opened another book.
- **A stuck Delivery no longer stops the connection check for good.** If Delivery does not answer within 30 seconds, the app asks again.
- **The shelf updates at once** after something you do (Stop sharing, an edit); only bursts of changes are merged.
- **Sharp covers for your own PDFs.** Your own PDF's card showed the small, blurry thumbnail made for other people; it now draws page 1 from your file.
- Removing a kept book right after opening it no longer leaves its stored-copy record behind.
- The screen tests pass again (they had been red since before 0.3.12).

## 0.3.14

- **Safer signing keys.** Each install signs the books it shares, so other people can tell a "stop sharing" message really came from you. Until now the key was made from the clock and a weak random number, which someone could have guessed. New keys now come from your computer's secure random source. On the first start of this version, Parallel Shelf makes a new key and announces your books again, signed with it. The old key is kept only so **Stop sharing** still works for books you shared before. If a new key cannot be made, the app says so and does not make a weak one.
- **Less memory left behind.** A share or download that was cancelled or failed could leave a whole book in memory. That memory is now freed, and one book held in memory is limited to 300 MB.
- **Add a book.** The **Add to Shelf** button is now called **Add a book**. It takes PDF, EPUB, TXT and MD files.
- The version shown by the app and sent to free-book sites now always matches the installed version.
- **Page numbers across the whole EPUB.** An EPUB now shows **Page X of N** for the whole book, and **Go to** takes a page of the whole book. While the pages are being counted the label says **Counting pages…**. Counting reads the chapters in a few large batches, only while nothing else is waiting.
- **Every book opens on page 1.**
- **Up and Down arrows scroll** the reader, the shelves and the Dashboard.
- Paging no longer skips a chapter while the next one is still loading.
- **Cleaner covers.** A cover much taller or wider than the card is shown whole instead of cut off. A book shared with only a small, blurry thumbnail gets a sharp cover from its file when the file can be fetched.
- **No more clogs.** A cover that had already arrived could start a loop of thousands of repeated requests. Some "try again shortly" steps were silently lost, which left some covers stuck. Every repeating check now waits for its answer, stops after a limit, or waits longer each time.

## 0.3.13

- Two buttons on the right: **Add to Shelf** and **Gutenberg Shelf** (online search).
- Free books from Project Gutenberg now get their cover.
- Fixed a crash in the cover cache on Qt 6.9.2.
- A shared download is no longer kept twice, and Cancel deletes a download you did not share.
- The reader's loading percentage sits above the line.

## 0.3.12

- Covers of other people's books load faster, straight from Logos Storage.
- The count at the bottom matches the shelves.
- Books someone stopped sharing stay hidden.
- A book with no cover still appears after a short wait.
- Find a free book: search Project Gutenberg and open-access papers.

## 0.3.11

- If one Logos node does not answer, Parallel Shelf asks the others instead of retrying the same one forever.
- An empty Parallel Shelf shows **Retry** when no node answers.

## 0.3.10

- Shelves fill without blinking: each book appears once its cover is ready, fades in once and stays put.
- The app stays responsive while covers load.
- Someone else's copy of a book you already have folds into your card.
- Your Shelf's limit counts only your own books.

## 0.3.9

- A book appears only once its cover has arrived, so shelves have no gaps.

## 0.3.8

- Covers come from each book's own file again, a few at a time.
- Loading no longer freezes Basecamp: signature work is remembered between restarts.

## 0.3.7

- Each install has a signing key, kept in Basecamp's data folder, not in the app folder.
- Shared books are signed. Books you shared earlier are signed and announced again.
- **Stop sharing** sends a signed message. Other apps then hide the book, unless someone kept a copy: they keep sharing it, and others can still get it.
- Copies people already downloaded stay with them. Unsigned or forged stop messages are ignored.

## 0.3.6

- Your book files stay after you quit.
- **Add** refuses a book already on a shelf, or a title already listed.
- Page pictures are sharper and cached.
- Reconnecting waits a little longer between tries and offers **Retry**.

## 0.3.5

- **Dashboard** replaces the sync log, with two tabs: your books and others', and a copyable log.
- Books you took from Parallel Shelf get a green **kept** tag.

## 0.3.4

- A copyable sync log, with smarter retries.
- Small covers travel with the shelf list when they fit, so covers show sooner.

## 0.3.3

- The loading circle shows only while a book is not ready to open.

## 0.3.2

- Opening a book shows real download progress.
- Hovering a book shows its title and author.
- Removing a book keeps its file, so it opens again without a new download.

## 0.3.1

- Shared books carry a small cover, so Parallel Shelf shows covers without downloading whole books.

## 0.3.0

- A fresh public shelf. Books shared with 0.2 versions are not carried over.

## 0.2.7

- Your Shelf is kept in Basecamp's data folder and no longer goes blank on restart.

## 0.2.6

- Fixed Basecamp refusing to load the app ("files were modified or damaged") after Add or Stop sharing.
- Removed test copies from the public shelf.

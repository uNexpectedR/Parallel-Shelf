# Changelog

What changed in each version of Parallel Shelf, newest first.

## 0.4.4: Bagira - The Guardian of the Parallel Shelf Multiverse

### Changed

- **The Shelf is on the logos.test network now, like Chat.** All apps in Basecamp share one Delivery node, and the first app opened picks its network. Until now the Shelf picked logos.dev and Chat logos.test, so whichever was opened second reached nobody. Books shared by older versions are on logos.dev: they come back as their readers update and open the Shelf.
- **A new install needs some minutes before others see its books.** On logos.test a node has to get its (free) membership first, which took 4 to 9 minutes when we tried it. What you share meanwhile is sent again by itself.
- **Static view where there is no graphics card.** Instead of falling back to the two bookcases, the app opens in Static view with the same places, cards and reader. Walking around and Room view are not offered, and a saved Room view setting is kept. If the room's file cannot be read, a message says so and offers to try again.

### Fixed

- **When another app has started Delivery, the Shelf asks the servers of the network it is on.** If that is not the Shelf's own network, it says so and does not keep trying. Your notes, pictures, scores and likes wait until the Shelf is back on its own network.
- **What did not get out is sent again.** Delivery first says "sent" and only later that a message reached nobody. That went unnoticed for everything but the book list.
- **The room keeps its words in place on a computer without the fonts it expects.** The notes board no longer hides the room's name in a middle-sized window, the score and the buttons under the dartboard stay on one line where the window has the room, the line of her tour fits a narrow window, and Bagira's longer lines and the Wiki's name on its screen are set smaller instead of being cut.

## 0.4.3: Bagira - The Guardian of the Parallel Shelf Multiverse

### Better

- **Look inside before you keep it.** A book from another reader waits in the hatch until you have looked at it: its cover, its size and how it begins. Then you put it on Your Shelf or discard it. Until you choose, your machine offers it to nobody. A discarded book is taken out of Logos Storage and its file is deleted.
- **Bagira has a voice of her own in English.** Her lines are recorded and come with the app, so she sounds the same on every computer. What has a title or a number in it is still said by your computer's own voice.
- **The Art names its two halves**: the easel, and the collection of every picture there is. It asks for a like where you enjoy a picture; the most liked one hangs by the door.
- **Get Books shows how a book begins** too, before you put it on Your Shelf.
- **Claim an NFT for beating Bagira at darts.** The card under the dartboard hands the finished game to Logos Pioneers, another Basecamp app, when you press **Claim an NFT**. Pioneers shows what it costs and asks before anything is paid.
- **The packages name their publisher**, the LNS name `parallelshelf`.

### Fixed

- **Privacy is off on a first start**, as intended. In 0.4.2 a new user found it switched on. Where it is on now it stays on: the switch is by the door.
- **Bagira's dunk.** The ball no longer shows up by the door for a moment when she lets go of it.

## 0.4.2: Bagira - The Guardian of the Parallel Shelf Multiverse

### Better

- **Opening the room no longer holds up the window.** It is made in the background, and you see its ground and the name meanwhile.
- **The Art.** The easel and the pictures by the door open one page: paint, follow a lesson, and see the pictures readers shared.
- **A tidier doorway.** Five places, with gold lines that lead from their numbers to the chosen view. Bagira's four offers stand on both sides of her.
- **Places and views while you walk.** In Room view they stand along the top. Press `V` to choose another view, or a number to go to a place.
- **`M` mutes every sound**, here and in the 3D view. All sounds are quieter than before, and the hatch has a sound of its own.
- **Bagira's dunk.** She waits until you are on your mark, then runs, jumps and goes through the ring with the ball.
- **Twelve recommendations** for each source on the Get books computer.
- **Suggested titles leave out the year of publication.** A year that belongs to the title stays, as in *1984*.
- **The node page says how long the node still waits** before it is online.
- **The Contributors** are counted from the history of the code, without generated lock files.

### Changed

- **The Privacy switch is off until you switch it on.** If you used an earlier version and never touched it, it stays on.
- **The 3D view is a new download** (141 MB). It takes the place of the one you have, and it is needed to open the 3D view again.

### Fixed

- **Walk around** works from an open page in Static view.
- Closing a page in the room leaves you free to walk.
- With the hatch right after a purr, its sound was left out.
- Fewer lines in Basecamp's log while the LNS Browser module does not answer, and none for the check of small covers.

## 0.4.1: Bagira - The Guardian of the Parallel Shelf Multiverse

### Better

- **The reader is one of the room's computers.** It has the casing and the dark screen of the List of Books, and more room for the page: what you can do with the book is along the top, the size, the page number and full screen along the bottom. Click the page number to go to another page. The book itself stays on a light page.
- **The forms you open from the room** look like the room's own questions.
- **Night.** A dark page with light letters for EPUB, TXT and MD books. The button is beside the text size, and the choice is kept.
- **The yellow line over the page shows how far you are** in the book.

### Fixed

- **Walking stops when you let go of the key.** In the room you could go on walking by yourself when Basecamp missed that a key came up.
- Yellow buttons on dark windows had light text that was hard to read.

## 0.4.0

### New

- **The room.** Your library as a place: bookcases, a desk with three computers, a reading corner, a paint station, a dartboard and a cat, Bagira, who shows you around. Your books and those of other readers stand on its shelves. The two bookcases of earlier versions open where the room cannot be drawn.
- **Three ways to see it.** **Static view** is a picture of each place with everything there to click, and opens at once. **Room view** is the room itself. **3D view** is an optional download for Macs with Apple Silicon (141 MB) that draws the room in a window of its own.
- **Another copy.** A book that cannot be fetched offers another copy, if somebody shares one. On the bookcases, a switch, **Available**, shows which books can be opened right now.
- **On the desk:** books from Project Gutenberg and the Internet Archive, papers by title, author or DOI, a few well-known works to start with, [Parallel Wiki](https://parallelwiki.org), and this machine's own Logos blockchain node with its log.
- **Requests.** A board where readers ask each other for books.
- **Paint and share.** An easel with lessons in **Learn to draw**, a collection of what readers shared, and likes. Pictures, notes and likes carry no name, and you can take them back.
- **Games.** Darts and a small hoop, alone or against Bagira. A finished game of 501 can go on a shared leaderboard.
- **Reading Shelf.** The books you marked for reading, on a bookcase of their own.
- **Serbian.** The app in English or Serbian, with a switch. Bagira's recorded Serbian voice is an optional download (34 MB).
- **List of Books** is the new name of the Dashboard, with its buttons along the top.

### Better

- **Nothing is fetched for a cover without you knowing.** Whoever sends you a file can see your address. Whole books are no longer fetched just to draw their cover, and a **Privacy** switch in the List of Books, on as it comes, stops single covers too. Small covers now come in packs of up to 100, through the mixnet when the switch is on.
- **A book you share on brings its picture along.** Your computer puts the small cover into a pack of its own, so others still get it when the first sharer is offline.
- **A book you take off Your Shelf is no longer offered to others** by your computer.
- **Your books are in the first list you send**, also when Basecamp runs with a data folder of its own. Others saw them up to 15 minutes later after a restart.
- **The log names the network the node is really on.** It said logos.test while the node was on logos.dev.
- **Shelves open more smoothly.** Covers that are not book-shaped, like square ones, were decoded twice.
- **Less work while offline.** Without a connection the app tries again every 30 seconds instead of every 5 to 10, and sends your book list once it is connected.
- **Book lists keep their distance.** At least 8 seconds lie between two lists you send, as intended; changes in between go out together.
- **Free books download beside everything else.** Pages, covers and sharing no longer wait while a book, a search or a cover comes from the web or from LEZ.
- **Big books have more time.** A download from the web or from LEZ may take up to nine minutes instead of three, so large scans arrive on slow connections too.
- **Cancel stops the download.** It went on to the end and left its file behind.
- **The drop folder remembers a book at once.** Closing the app within half a second of it listed the book as skipped at the next start.
- **Shorter titles.** What a file name adds to a title is left out, and long titles are cut where there is little room.
- **Less work in the background.** Rows, covers and lists are made when they come into view, and the app wakes only when something is due.
- British spelling in the messages that said "catalog", "initialize" and "authorized".

## 0.3.18

- **Drop folder.** Turn it on in the Dashboard, and books you put in the folder "Parallel Shelf Drop" in your home folder are added and shared, also over SSH. The first time you see a list with each title and author, to correct or leave out; nothing is shared before you confirm. Tick **Ask me before sharing books I put in later** to confirm later ones too. Your files are never moved or changed.
- **Stop sharing many books together.** Click **Select** in the Dashboard, tick the books or **Select all**.
- **Shared books stay available.** Logos Storage deletes a file 30 days after it came in. The books you share or keep, their covers and your book list are put in again after 20 days, under the same address, while Parallel Shelf is open.
- **File names stay private.** A shared book goes out under a neutral name instead of the name of your file. Downloads are named after the title. Books you already share keep their name and address.
- **Limits on what others send.** Files, covers, messages and book lists from others are limited in size and in the work they can cause. Only the people who shared a book can take it back, and a list cannot hide or replace somebody else's book.
- **More privacy.** If you share nothing, nothing is sent. Books you got privately are not in the list you send. Books fetched only for their cover are not offered to others. Only you can read the file with your signing key.
- **All books of people who share more than 50** are shown.
- **Quick start with many books of your own**, tested with 2,000.
- The app remembers the last 5,000 books you stopped sharing instead of 500.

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

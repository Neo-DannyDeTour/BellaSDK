<img src="https://github.com/UnrealDanny/BellaSDK/blob/main/assets/Bella_SDK_Logo.svg">

![Godot 4.8](https://img.shields.io/badge/Godot-4.8-478CBF?logo=godotengine&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)
![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Linux-lightgray.svg)
![Genre](https://img.shields.io/badge/Genre-FPS-red.svg)
![GDScript Lines](https://img.shields.io/badge/GDScript-61k%2B_lines-7852FF?logo=godotengine&logoColor=white)
![Total Lines](https://sloc.xyz/github/Neo-DannyDeTour/BellaSDK)
![Accessibility](https://img.shields.io/badge/Accessibility-Piper_TTS_(WIP)-blueviolet)
![Last Commit](https://img.shields.io/github/last-commit/Neo-DannyDeTour/BellaSDK)
![Repo Size](https://img.shields.io/github/repo-size/Neo-DannyDeTour/BellaSDK)
![Static Typing](https://img.shields.io/badge/Static_Typing-Strict-success.svg)
![GDLint](https://img.shields.io/badge/GDLint-Enabled-blueviolet.svg)
![Performance](https://img.shields.io/badge/Target-60_FPS-brightgreen.svg)
![GitHub Repo stars](https://img.shields.io/github/stars/Neo-DannyDeTour/BellaSDK?style=flat-square&label=STARS&labelColor=444444&color=223b47)
![GitHub forks](https://img.shields.io/github/forks/Neo-DannyDeTour/BellaSDK?style=flat-square&label=FORKS&labelColor=444444&color=223b47)
![GitHub Downloads (TOTAL)](https://img.shields.io/github/downloads/Neo-DannyDeTour/BellaSDK/total?style=flat-square&label=DOWNLOADS%20%28ALL%20TIME%29&labelColor=444444&color=223b47)
![GitHub Downloads (latest release)](https://img.shields.io/github/downloads/Neo-DannyDeTour/BellaSDK/latest/total?style=flat-square&label=DOWNLOADS%20%28LATEST%20RELEASE%29&labelColor=444444&color=223b47)
[![Build Status](https://github.com/Neo-DannyDeTour/BellaSDK/actions/workflows/ci-build.yml/badge.svg)](https://github.com/Neo-DannyDeTour/BellaSDK/actions)
[![Tests Status](https://github.com/Neo-DannyDeTour/BellaSDK/actions/workflows/code-quality.yml/badge.svg)](https://github.com/Neo-DannyDeTour/BellaSDK/actions)
[![YouTube](https://img.shields.io/badge/YouTube-DannyDeTour-FF0000?logo=youtube&logoColor=white)](https://www.youtube.com/@DannyDeTour)


<b>BellaSDK</b> - a modern replacement for Hammer/Source to help noobs quickly start prototyping their next masterpiece instead of wasting valuable months trying to add fucking crouching mechanic to a 35 year old engine that was specifically made for FPS! Fuck Unreal you fucking sack of shit!!!

### 🚀 Quickstart

#### Option A — Fast SDK Setup (`stubs` mode — No External Downloads or Git LFS Required)

Ideal for reading GDScript, fixing bugs, or running headless GUT tests without downloading >4 GB of assets:

1. **Clone the repository and bootstrap local stubs:**
   ```bash
   git clone https://github.com/Neo-DannyDeTour/BellaSDK.git
   cd BellaSDK
   ./tools/scripts/update_assets.sh --mode stubs
   ```
   *(Windows: `tools\scripts\update_assets.bat --mode stubs` — requires only Python 3 standard library, no `pip` or network access.)*
   - Generates lightweight valid placeholder files for missing gitignored assets and unresolved Git LFS pointers.
   - Marks stubbed tracked LFS pointers with `git update-index --skip-worktree` so `git status` remains clean and placeholders cannot be committed by mistake.
2. **Open in Godot 4.8:**
   - Launch **Godot 4.8** and import `project.godot`.
   - Press **Play (`F5`)** to boot directly into the self-contained procedural greybox FPS starter scene (`levels/fallback_blockout.tscn`) — works out of the box on Linux (X11 & Wayland) and Windows with zero external downloads.
   - Controls: `WASD` move, `Space` jump, `Shift` sprint, `Ctrl` crouch, mouse look, `Esc` release cursor.

#### Option B — Full Asset Setup (`full` mode — Commissioned 3D Models, Textures & Audio)

For level designers and creators who want the complete production assets:

1. **Sync full assets via the bootstrap script:**
   ```bash
   ./tools/scripts/update_assets.sh --mode full
   ```
   *(Windows: `tools\scripts\update_assets.bat --mode full`)*
   - Automatically resets any active stubbed pointers, pulls Git LFS objects when `git-lfs` is installed, and downloads + SHA-256 verifies any external archives declared in `tools/scripts/asset_manifest.json` (or overridden via `--manifest-url` / `--archive-url` / `BELLASDK_ASSET_ARCHIVE_URL`).
   - You can also download the full project archive (>4 GB) manually from the [Google Drive Folder](https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link) and extract its `assets/`, `npcs/`, and optional `addons/` folders into the repository root.
   - On the next launch, `levels/testbed_loader.tscn` automatically detects the installed production assets and boots into the full `levels/game_test.tscn` level.
   - Optional addons (`addons/piper_tts_extension/` for `TTSManager` and `addons/humanizer/` for `HumanizerAPI`) are registered automatically at runtime when present.

#### Switching Modes / Resetting Tracked Pointers (`reset` mode)

If you started in `stubs` mode and want to restore tracked Git LFS pointers before switching to full assets:

```bash
./tools/scripts/update_assets.sh --mode reset
```

> **Note on `tools/scripts/colab_asset_sync.py`:** `colab_asset_sync.py` is **not** a general project asset bootstrapper. It is a specialized ingestion bridge that only unpacks and validates Google Colab 3D prop bundles (GLB + ORM textures) into the gitignored `assets/models/` directory.

### 🎮 Project Downloads & Community Feedback

<p align="left">
  <a href="https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link">
    <img src="https://img.shields.io/badge/Google_Drive-Full_Project_(>4GB)-4285F4?style=for-the-badge&logo=googledrive&logoColor=white" alt="Full Project Download" />
  </a>
  &nbsp;
  <a href="https://forms.gle/JnrmTWLiLv5Mhzfg8">
    <img src="https://img.shields.io/badge/Google_Forms-Leave_Feedback-7248B9?style=for-the-badge&logo=googleforms&logoColor=white" alt="Feedback Form" />
  </a>
</p>

> [!TIP]
> ### 📦 Full Project (>4GB)
> The repository is synchronized daily at **6:00 PM**. If you need the complete game assets, levels, or working trees that exceed Git LFS limits, grab the latest archive directly from the [Google Drive Folder](https://drive.google.com/drive/folders/1EIplMuRXGZBpfP5XdidS_mtlFUrvjh8J?usp=drive_link).

> FUCKING FINALLY! I've been searching for a solution for months now. Motherfuckers! Why can't it be easier?! There should be buttons on GitHub automatically offering different options: Drive, Box, Yandex, Yo momma's asshole but NOOOO! You're going to waste hours because we want you to pay for LFS. Sluts!

> "Oh, no! AI is making us stupider. We rely on it more and more". Yeah, I wonder why? I can't fucking find anything anywhere by just googling or applying my intuition. AI currently is the only way I can learn about already existing features and how to use them. UI/UX sucks balls these days. It's like all of these "designers" are being pumped full of narcotics and gay propaganda in order to produce the most insufferable interface imaginable. Shit happens, sure. We all start somewhere. First version is going to be whore-bitch but with enough time and feedback they should be able to fix it and make it *chef's kiss*. WHERE IS IT?!! Why nobody's showing me all the features GitHub and other services have to offer? Them whores keep stopping the game in order to show people how to walk and crouch but when it comes to programming and actually mentally heavy stuff - crickets. And then they keep asking everyone "How could Lenin gain power?" Cuz this is bullshit that doesn't work at all even tho it can be solved in a year or two.

> [!IMPORTANT]
> ### 💬 Share Your Thoughts & Prayers
> **Do you want better games or not?!** How are we supposed to give you what you want if you're not sharing your deepest, darkest desires with us?
>
> 👉 **[Click here to confess via the Feedback Form](https://forms.gle/JnrmTWLiLv5Mhzfg8)**

## <u>BellaSDK - a fun project</u>

I like Neil Druckmann.
Every time people ask him <i>"Who's the target audience for this?"</i> or <i>"Why u no listen to our feedback?"</i> he just says <i>"I don't care. This is how I feel"</i>.
I respect that and also decided to go against the general consensus that games can ONLY be about gay and lame chicks doing misery porn like that [Save 10% on 1348 Ex Voto](https://store.steampowered.com/app/1895900/1348_Ex_Voto/) game.
WHAT WERE THEY THINKING?! They could make it so great.

<i>"Boys in heavy armor - sure, totally, no questions about it. BUT WHAT IF... GIRLS (yes, turn everyone into girls) in heavy armor?"</i>
Their squires are going to be little boys that girl knights are going to tease and harass.

<i>"Ugh! Don't keep me waiting. EVER!"<br>
"Sorry Mistress"<br>
"For the next 40 days we're going to be out there, in the wild. Can you even handle the smell?"<br>
"I'll do my best, Your Highness!"<br>
"I can't move my left right now because of my trauma. You're going to scratch my back, worm!"<br>
"Yes, My Lady!"<br>
"And next year I'm going to the Holy Land"<br>
"I'm coming with you, Madame!"<br>
"You're coming only if I will tell you to come. Prove yourself first, boy"<br>
"Yes, Mistress!"<br>
"Latch my visor properly. I don't wanna die like King Henry II of France. You know what? If any peck of dust falls into my eye - I'll personally flay you from head to toe"<br>
"I'll take care of everything, My Lady"<br>
"You better! Your skin is on the line. HA!"<br>
</i>

(I wonder how we're going portray the Tross and "Hurenweibel" in later games)

If you feel unsure - just ask Japan. They've been doing samurai chicks, sci-fi chicks, cat chicks, all sorts of chicks for decades now.
I'd've paid a huge buck to play a game about chicks doing knight shit in semi-historically accurate armor and setting! IT'S SO COOL!
Just hire [Jill Bearup](https://www.youtube.com/@JillBearup/videos) and [Lindsay Holiday](https://www.youtube.com/@LindsayHoliday/videos) or somebody along those lines! Don't try to outsmart history.

<video src="https://github.com/user-attachments/assets/43ca01a8-8f42-4e08-864a-bf79fff71691" width="50%" autoplay loop muted playsinline></video>
<video src="https://github.com/user-attachments/assets/73c22186-72a1-4604-bfb0-c6b80381f615" width="50%" autoplay loop muted playsinline></video>

A bit of cool shit is all I want these days.
What is cool: dark ambient is cool, Arnold is cool, war is cool (to be fair: I'm a sweet kind of guy, a chill guy, a peace loving guy but if a dude doesn't wanna kill infidels to retake the Holy Land every once in a while - that's no dude. That's a reverse trap at best), Warhammer40k is cool (not the modern day stuff of course. I'm talking about Adrian Smiths 3rd and 4th editions. Bimbolicious-goodilicious from the visual standpoint!), loud boom-sticks are cool, goth/alt chicks are cool (but no tattoos and I'm not into piercings either), horrors are cool (body horror, psychological), break-core is cool, Half-Life is... meh (it insists upon itself and the fan-base is weird: "Have you ever heard about Ravenholm? It's a town full of zombies. AT NIGHT! There are slow zombies from John Romero's movies, fast zombies from 28 days later, face huggers from Alien, crazy people from your side of the family, traps from that old Peter Jackson's movie. I've never seen anything like that! SOOOOO UNIQUE! I live under a moss and eat rock"), Resident Evil 2 remake level design is sweet, gothic and post-soviet architecture is Pure At Moe's Sphere, fast (red) cars, Giger, zombies, John Carpenter, such classics as Dorian Grey, The Metamorphosis by Kafka, Kholstomer. The first 5 minutes after shower. Quesadillas with marinated hot peppers.

Anyway, all I wanna say is that <i>"The client is always right"</i> and if our modern AAA industry refuses to understand this simple principle and APOLOGIZE - SICKNESS BEGONE! We don't need you no more. Why keep wasting time on arguing with these oafs when we can do our own shit. Fun shit! Cool shit! It's both educational and much more productive even if it's mid. Our "mid" is 100x better than their "Best of The Year".

And so I decided to create BellaSDK - a free Source/Hammer killer to help noobs quickly get into GD/LD using modern-day tools. Hammer was a good hoor. A total beast! Great memories but it's time to move on. Unity keeps shooting itself in the foot and Unreal is a huge pile of shit that is thousands of years old. Everybody pooped there: mammoths, seals, birds, the whales and the snail, and even Gary The Stinky Pooper. You know who I'm talking about.

Back to BellaSDK: I want this sweet little princess to have everything: all the gameplay mechanics such as boom-sticks, interactions, movements, AI, physics, puzzles, dialogue systems, handholding, (at least) 5 kids, a nice house, plenty of sausages, a good economy around, you name it. High level of interactivity and hand-crafted approach all the way through!

<video src="https://github.com/user-attachments/assets/558138a8-2fce-4490-b800-fbf3a2b07351" width="50%" autoplay loop muted playsinline></video>
<video src="https://github.com/user-attachments/assets/17393d66-4208-4b34-a6a3-3508d1e72c7b" width="50%" autoplay loop muted playsinline></video>

Besides that I also want textures, models (especially barrels), sounds, animations, VFX, elves, good and easy-to-use scripting system, doors that always open AWAY from you (if you are into that sort of thing)!

As for the story: I asked myself "what's the most honest thing?" A cute, lost, vulnerable girl in a dire situation, surviving against insurmountable odds because she's dedicated, confident, witty and (most importantly) has a good soul. That's HONEST! Always has been.

As someone from the Igromania Magazine once said: HL was created by enthusiasts. HL2 - by professionals. Based on that logic HL3 is going to be created by old farts who couldn't care less. The real HL3 can only be created by US - The People.

And most importantly: I need your help. Take it, criticize it, send feedback, give advice. Just please don't ignore me.

------------------
### 📁 Project Architecture & Directory Layout
Looking for where specific features, scenes, or scripts lie? Read the comprehensive [Directory Structure & Domain Architecture Guide](docs/DIRECTORY_STRUCTURE.md).

### 🛠️ Contributing & Local CI Setup
For local Python environment setup, pre-commit hooks, GDScript formatting/linting, headless GUT tests, and MkDocs builds, see [AGENTS.md](AGENTS.md).

------------------
3D Assets are made by Lucas Manzoni [@luanmanz on Fiverr](https://www.fiverr.com/luanmanz?source=inbox)

Sounds are made by Gerard Velez [@gerard_98 on Fiverr](https://www.fiverr.com/inbox/gerard_98)

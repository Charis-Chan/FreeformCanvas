# What is it
Freeform Canvas is a platform fighting game geared to showcase flashy combos and different playstyles. It includes 2 characters, each with their own gimmick to start and extend combos, 1 stage, a way to play single player with CPU levels going up to 10, a local versus gamemode, and a CPU vs CPU gamemode for analysis of how the CPU acts and visuals.

# 3 good and bad things
3 things that went well include the following:

- all the tuning lives in the data
- - with all of the data living directly in the data folder, it is well organized and easy to read to tune the numbers with a way to reload with the game opoen
- - every playtest fix/change was a data edit within the data folder.
- - worked well since wrong valies are printed out and prevents the issue from becoming silent bugs.
- - this made it really easy to balance as all the numbers were right in front of me with an easy access to be able to check it directly in game right after a change is made.

- playtests drove change:
- - all playtests requests and feedback were pushed into the final game
- - this worked well since every request was put as a scope entry/commit with a playtest label so everything would be done and nothing would get lost.
- - the request that surprised me the most was how side strong was way too strong at first to the point it made the game way too trivial.

- Core fully shipped
- - every feature the in the Code section of the scope.md was shipped.
- - while the core features grew around 3x its original size with nothing removed, every change was written with a reason attatched as to why it was added.
- - every addition was worth adding since it affected the feel of movement, loops, and gameplay and greatly improved the experience of the game.

3 things that did not go as well include the following:

- Art
- - Art was a really big bottleneck due to time constraints and burnout. a lot of sprites were redrawn to match the feel of the gmae while some were changed to match the data of moves.
- - 7 sprites were handdrawn while 29 were made with Claude Code.
- - Because of how late David's (character 2) sprites came in, the playtesters did not get to see his moves and animations (still playtested by me to ensure it still fit)
- - due to intense burnout, spriting became difficult to complete solely by hand and needed the help of AI to complete the sprites and animations

- balance problems were foudn late
- - many of the balancing issues came very late into the development as noted by the dates in the playtest_notes.md
- - earlier playtesting would have been able to resolve some of the issues that were found later on that could have been implemented sooner to maintain the balancing of the game

- multi-chat workflow
- - multiple AI chats were run in parallel that also edited the same files, leading to accidental overrides occasionally.
- - some files had to be rewritten multiple times do to a conflict in the 2 chats version of files
- - this was fixed by ensuring that the version of the file was checked before changes were made to it.
- - a way to remedy this from the beginning was to include in the instructions to constantly cross-check the file they have before editting it to ensure its the same, leading to less conflcits and rewritten files.

# Known Bugs
- level 1 CPU vs CPU matches would take really long
- fixed window: no fullscreen or resizing
- no key rebinding

# AI disclosure
- ATTRIBUTION.md has the details for each and every file
- AI did most of the code, 29 of the sprites and the documentation and diagrams and store page.
- AI work was checked at every stage of implementing every feature to ensure it fit with the vision of the game.

# Future plans/roadmap
- more characters (was in the plans)
- more stages
- CPU combo routing
- keybind remapping
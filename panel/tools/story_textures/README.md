# Pictures of the sign in stories

The blocks, animals, people and items of the animated stories next to the sign in form are drawn from these pictures. None
of them are from Mojang. Do not add a picture unless its license allows it in a product that is sold.

Do not trust the license of a pack alone: compare its pictures with those of the game. Reworkbench, for one, is offered under
CC BY 4.0, but its grass, gravel, cobblestone and deepslate are pixel for pixel those of the game.

## Where they come from

| Folder | From | Version |
| --- | --- | --- |
| `pixel_perfection` | [Pixel Perfection](https://www.minecraftforum.net/forums/mapping-and-modding-java-edition/resource-packs/1242533-pixel-perfection-now-with-polar-bears-1-11) by Hugh "XSSheep" Rutland, from the [Internet Archive](https://archive.org/details/pixel-perfection-v-3.6) | 3.6, 7 December 2016 |
| `mineclonia` | [Mineclonia](https://codeberg.org/mineclonia/mineclonia), which continues that pack. With work of Nova Wostra (Pixel Perfection Legacy), MysticTempest (zombie, enderman), kingoscargames (chicken) and the other contributors | `b3eea695b3abf7bd1b145d969c700af10b90c855` |

The files are as they were, only without their folders. `chest.png` was `entity/chest/normal.png`.

## License

[Creative Commons Attribution-ShareAlike 4.0 International](https://creativecommons.org/licenses/by-sa/4.0/), whose text is in
`LICENSE.md`. The author adds: "Feel free to use these textures in any mixpack, project, game or whatever you want (paid or
unpaid). However, I'd appreciate it if I was credited for all the hard work I've put into these textures."

It asks for three things:

- **Credit.** Name the makers, the license and that the pictures were changed. `panel/assets/story_textures/CREDITS.txt` does that
  in every copy of the panel.
- **The same license for changed pictures.** This holds for `pictures.png`, for the colors and drawings that the panel makes out of
  them, and for nothing else of Typewriter.
- **No locks.** Nothing may keep people from copying the pictures.

## Changing them

Add or remove a file in a folder here, and run `bun panel/tools/story_textures/pack.ts`. It writes one picture with all of them, and
where each is in it. `_paintBlocks` and the functions like it give them their names, colors and sizes in the stories.

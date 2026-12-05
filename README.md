# StudAsset3D

StudAsset3D is an Agent Skill for building and animating editable voxel pets, creatures, plants, props, and environment pieces in Blender or Roblox Studio.

![Voxel English Bulldog multi-view concept sheet](skills/studasset3d/assets/voxel-bulldog-concept.png)

## Install with the Skills CLI

Install [Node.js](https://nodejs.org/) 22.20 or later. Extract the release ZIP, or use a local checkout. From the project where you want to use the skill, run the following command with the path to the extracted `studasset3d` folder or the checkout. [Skills CLI installation guide](https://github.com/vercel-labs/skills#install-a-skill)

```sh
npx skills add "<path-to-studasset3d>" --skill studasset3d --agent codex
```

Omit `--agent codex` to choose another compatible agent, or add `--global` to install across projects. When the source repository is available on GitHub, you can also pass its GitHub URL to the same command.

## Use the skill

In Codex, invoke the skill with `$studasset3d`. In other compatible agents, select the skill or mention it in your request.

```text
$studasset3d Create an editable voxel English bulldog with a fawn coat and cream markings.
```

- For a new asset, the skill asks which app to use and how to handle the reference.
- Square, beveled studs are the default unless you ask for a smooth finish. Props, environment pieces, and plants get studs on all six sides, including the underside. Creatures and characters get studs on broad upward surfaces.
- Props and other inanimate assets stay static unless you request animation. The skill offers animation after verifying a new living asset, including a plant, if you have left that choice open.

To work in an open Blender or Roblox Studio session, the agent needs local access to the app or a way to run scripts there. Install Blender or Roblox Studio separately.

- [Beveled square stud normal map](skills/studasset3d/assets/stud-normal-atlas.png) and [round stud reference](skills/studasset3d/assets/stud-reference.png)
- [Voxel animal motion guide](skills/studasset3d/references/animal-motion.md)
- [Editable Bulldog Idle and Walk example](skills/studasset3d/assets/voxel-bulldog-animations.blend)
- [Roblox Studio animation guide](skills/studasset3d/references/studio-animation.md)
- [Sunflower GLB and animated import walkthrough](skills/studasset3d/references/studio-animated-import.md)
- [Verification prompts and results](skills/studasset3d/references/skill-checks.md)

## Animation setup

Open the [editable Voxel Rabbit project](skills/studasset3d/assets/voxel-rabbit-animations.blend) in Blender. Select `ARM_VoxelRabbit`, choose `AN_VoxelRabbit_Hop_loop` in the Action Editor, and play frames 1–32 at 24 fps.

![Voxel Rabbit Hop pose sheet showing the crouch, push-off, apex, front-foot landing, settle, and stud detail](docs/images/voxel-rabbit-hop-qa.png)

## License

[MIT](LICENSE)

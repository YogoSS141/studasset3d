# StudAsset3D

StudAsset3D is an Agent Skill for building and animating editable voxel pets, creatures, plants, props, and environment pieces in Blender or Roblox Studio.

![Voxel English Bulldog multi-view concept sheet](skills/studasset3d/assets/voxel-bulldog-concept.png)

## Installation

### 1. Requirements

- [Node.js](https://nodejs.org/) 22.20 or later to run `npx`.
- Blender or Roblox Studio, depending on where you want to build assets.

### 2. Install StudAsset3D

Run the command for your setup from your project folder.

| Install for | Command |
| --- | --- |
| Current project | `npx skills@latest add YogoSS141/studasset3D` |
| All projects | `npx skills@latest add YogoSS141/studasset3D -g` |
| Codex only | `npx skills@latest add YogoSS141/studasset3D -a codex` |
| Local checkout or extracted ZIP | `npx skills@latest add ./studasset3d` |

Use `-a` with the name of your agent to select it directly. For a local install, replace `./studasset3d` with the path to your extracted `studasset3d` folder or checkout. [Skills CLI installation guide](https://github.com/vercel-labs/skills#install-a-skill)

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
- [Read-only Roblox Studio asset inspector](skills/studasset3d/references/studio-asset-inspection.md)
- [Floor placement repair for Roblox Studio models](skills/studasset3d/references/studio-floor-repair.md)
- [Modular fence kit and seam checks](skills/studasset3d/references/studio-fence-kit.md)
- [Preview and assemble a grid fence in Studio](skills/studasset3d/references/studio-fence-grid.md)
- [Preview and assemble a modular footpath in Studio](skills/studasset3d/references/studio-path-grid.md)
- [Preview ramps and stairs on a graded walkway](skills/studasset3d/references/studio-graded-walkway.md)
- [Roblox Studio animation guide](skills/studasset3d/references/studio-animation.md)
- [Animal motion gallery and guide](skills/studasset3d/references/animal-motion-gallery.md)
- [Ground-following animal motion with obstacle detours](skills/studasset3d/references/studio-animal-terrain.md)
- [Lock a planted paw during turns](skills/studasset3d/references/studio-paw-lock.md)
- [Drive a multiplayer NPC and synchronize its poses](skills/studasset3d/references/studio-multiplayer-npc.md)
- [Check a bulldog's turn and a rabbit's landings](skills/studasset3d/references/studio-gait-cases.md)
- [Studio QA panel and arena for walkway seams and paw contact](skills/studasset3d/references/studio-qa-arena.md)
- [Reusable animal motion templates](skills/studasset3d/references/animal-motion-templates.md) and [Play Mode motion checker](skills/studasset3d/references/animal-motion-checker.md)
- [Build a voxel animal rig](skills/studasset3d/references/studio-animal-rig.md) and [drive it toward a point](skills/studasset3d/references/studio-animal-motion-controller.md)
- [Sunflower GLB and animated import walkthrough](skills/studasset3d/references/studio-animated-import.md)
- [Verification prompts and results](skills/studasset3d/references/skill-checks.md)

## Animation setup

Open the [editable Voxel Rabbit project](skills/studasset3d/assets/voxel-rabbit-animations.blend) in Blender. Select `ARM_VoxelRabbit`, choose `AN_VoxelRabbit_Hop_loop` in the Action Editor, and play frames 1–32 at 24 fps.

![Voxel Rabbit Hop pose sheet showing the crouch, push-off, apex, front-foot landing, settle, and stud detail](docs/images/voxel-rabbit-hop-qa.png)

## Check a release

From the repo root, run `python tools/check_skill_package.py --install` to check internal links and verify a clean Codex installation. The installation check compares the installed files with the source and needs Node.js and Skills CLI. Omit `--install` to check the links only.

## License

[MIT](LICENSE)

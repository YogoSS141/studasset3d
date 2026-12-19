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

For a new asset, the skill asks which app to use and how to handle the reference. Direct editing requires access to Blender or Roblox Studio. See the [skill guide](skills/studasset3d/SKILL.md) for building, animation, and inspection workflows.

## Animation setup

Open the [editable Voxel Rabbit project](skills/studasset3d/assets/voxel-rabbit-animations.blend) in Blender. Select `ARM_VoxelRabbit`, choose `AN_VoxelRabbit_Hop_loop` in the Action Editor, and play frames 1–32 at 24 fps.

![Voxel Rabbit Hop pose sheet showing the crouch, push-off, apex, front-foot landing, settle, and stud detail](docs/images/voxel-rabbit-hop-qa.png)

## Check a release

From the repo root, run `python tools/check_skill_package.py --install` to check internal links and verify a clean Codex installation. The installation check compares the installed files with the source and needs Node.js and Skills CLI. Omit `--install` to check the links only.

Run `python -B -m unittest discover -s tests -v` to check how StudAsset3D handles saved Slate Wall Kit evidence and mismatched GLBs. Check studs visually and run avatar traversal separately in Roblox Studio.

Run `blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tests/blender_preflight.py` from the repo root with Blender 5.2 LTS on your path. It runs the GLB preflight against the painted crate and watering can, checking overlapping paint UV faces and the triangle budget. The tests do not save either Blender file.

The [GitHub Actions workflow](.github/workflows/studasset3d-checks.yml) runs the package, wall restore, and Blender preflight checks for changes to `main`.

## Update a local Codex installation

Make changes in this repository under `skills/studasset3d`. Run `python tools/check_skill_package.py --sync-codex` from the repo root to check links, install the current skill under `~/.agents/skills/studasset3d`, and verify the copied files byte for byte. The command saves the previous installation under `~/.agents/skill-backups/studasset3d` when it replaces it. Use `--codex-skills-dir` if Codex reads skills from another directory.

## License

[MIT](LICENSE)

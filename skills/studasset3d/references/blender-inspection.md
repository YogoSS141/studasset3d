# Check a selected Blender asset from Codex

In Blender, select the mesh objects you want to check in **Object Mode**. In a Codex session with the [StudAsset3D MCP server](studio-mcp-server.md), ask `$studasset3d check the selected Blender meshes`. The `check_blender_selection` tool reads the live selection through the optional StudAsset3D Blender add-on. It preserves the scene, selection, and file. Blender and Codex must run under the same local user.

## Install the Blender add-on

Create the add-on ZIP from the skill directory. On Windows, run this in PowerShell.

~~~powershell
$addonFolder = Resolve-Path -LiteralPath 'scripts/blender_addon/studasset3d_blender'
$zipPath = Join-Path ([IO.Path]::GetTempPath()) ("studasset3d-blender-" + [guid]::NewGuid() + ".zip")
Compress-Archive -LiteralPath $addonFolder.Path -DestinationPath $zipPath
$zipPath
~~~

In **Edit → Preferences → Add-ons**, open the top-right menu, choose **Install from Disk**, and select the ZIP. Enable **StudAsset3D Blender Inspector**. Install and enable the add-on again after updating its files. [Blender Add-ons preferences](https://docs.blender.org/manual/en/5.0/editors/preferences/addons.html#installing-legacy-add-ons)

The add-on exchanges inspection requests and reports with the local skill. To disconnect Blender, disable the add-on in Preferences. Open a fresh Codex session with the existing StudAsset3D MCP registration. If several Blender instances are enabled, pass the intended file name or session ID in `blender`. Use one Blender window per instance.

If the MCP tool is unavailable, use the [local CLI](../scripts/inspect-blender-mcp.py) with the enabled add-on.

~~~powershell
python scripts/inspect-blender-mcp.py
python scripts/inspect-blender-mcp.py --blender "Garden Crate.blend"
~~~

## Read the report

- Check size in Blender units, the object's world-space origin and axes, and the scene unit scale against the asset brief. To document an asset's intended front, set the optional object custom property `StudAsset3DFrontAxis` to the known local axis, such as `+Y`. For an untagged mesh, look at the silhouette to confirm the intended front.
- Check the materials and UVs. The report flags problems with the stud normal map and reports unpacked and missing image textures it can verify. Use the [stud texture pass](blender-route.md#apply-and-check-stud-textures) to inspect spacing and visible stud coverage, including the underside of props. Complex or unrecognized materials can require visual review.
- For an intentionally smooth asset, pass `studded=false` on MCP or `--smooth` on the CLI. The inspector still checks texture portability. A packed image travels with the `.blend` file. Verify FBX or GLB embedding separately when exporting.

## Verify the checker

Use a temporary mesh with UVs, a declared front axis, and a packed square stud normal map connected through a tangent-space Normal Map node to the active material. Check its size, origin, and orientation against known values. On a temporary copy, unpack the image and leave the normal connected. Expect an unpacked texture finding. Disconnect the normal from the shader and expect a stud normal finding. For an untextured primitive, use the smooth option and confirm the stud requirements are skipped. Verify the selection and material graph before and after each inspection.

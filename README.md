# RigPop

<img src="assets/rigpop-icon.png" alt="RigPop logo" width="128" height="128">

English | [简体中文](README_ZH.md)

A Windows editor for drawing, rigging, and animating pixel-art characters. Create a
character in one project and export it as a Godot character package or a standalone Windows desktop pet.

RigPop is an early-stage demo with a Simplified Chinese interface.

[Download for Windows](#download) · [User guide](docs/user_guide.md) · [Build from source](#development)

![RigPop's layered pixel canvas with the character preview, layer list, and timeline](docs/screenshots/pixel-canvas.png)

*The layered pixel canvas on the `main` branch.*

## Download

**Public Windows demo (v0.1.3)** · [Download ZIP](https://github.com/LittleCxwx/RigPop/releases/download/v0.1.3/RigPop-0.1.3-win64.zip) · [Release notes and checksum](https://github.com/LittleCxwx/RigPop/releases/tag/v0.1.3) · [v0.1.3 user guide](https://github.com/LittleCxwx/RigPop/blob/v0.1.3/docs/user_guide.md)

Extract the entire ZIP into a writable folder and run `RigPop.exe` from the extracted folder.
The portable build runs on Windows 10/11 x64 with a graphics driver that supports OpenGL 3.3.
It does not require Godot or Python.

**Development version (`main`).** The layered pixel canvas, mesh deformation keyframes, and
pendulum physics simulator are available when you build from `main`. [Build instructions](docs/build_and_release.md)

## Features on the main branch

- **Draw and import.** Work on individual layers in the pixel canvas, import layered PSD files, or slice sprite sheets. Start from a stick figure or typing cat template.
- **Rig and animate.** Bind parent and child parts, animate transforms and mesh deformation with keyframes, and draw or swap artwork frame by frame.
- **Simulate physics and effects.** Anchor accessories with mesh glue and tune individual segments in a live pendulum preview. Add procedural particles to actions and desktop-pet shortcuts.
- **Preview and export.** Test keyboard and mouse controls in the game and desktop previews. Export editable projects, Godot character packages, or Windows desktop pets with custom icons.

## Getting Started

Choose a character template or import artwork, edit the layers and animation on the timeline,
then preview the result before exporting. Use the folder icon in the character library to find your local projects.
Keep each project's JSON and PNG files together when moving it to another computer.

See the [user guide](docs/user_guide.md) for the editing and export workflows.

## Development

Use **Godot 4.7.2 stable, standard edition**.

1. Clone or download this repository.
2. Import the root `project.godot` in Godot and wait for resource import to finish.
3. Press **F5** to run the application.

Windows builds also require PowerShell 7 and Python 3.12.
See [Build and Release](docs/build_and_release.md) for build commands and packaging.

## Documentation

The detailed guides are currently available in Simplified Chinese.

| Document | Contents |
| --- | --- |
| [User Guide](docs/user_guide.md) | Character editing, animation, previews, and exports |
| [Project Format](docs/format.md) | Project data and export contracts |
| [Build and Release](docs/build_and_release.md) | Windows builds, application icons, and distribution |
| [Development Guide](docs/development.md) | Architecture, module boundaries, and verification |

## Contributing

Use [GitHub Issues](https://github.com/LittleCxwx/RigPop/issues) to report bugs or discuss changes.
Read [AGENTS.md](AGENTS.md) and the [development guide](docs/development.md) before contributing code.

## License

RigPop's original source code and documentation are licensed under the [MIT License](LICENSE).
Third-party components and separately identified assets retain their own licenses;
see [Third-Party Notices](THIRD_PARTY_NOTICES.md).

Artwork and characters created or imported by users retain their respective owners' rights.

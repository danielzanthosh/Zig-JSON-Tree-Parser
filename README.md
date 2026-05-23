# Zig JSON Tree Parser

A zero-dependency CLI tool written in Zig that parses a JSON file and prints the actual data structure as a colored visual tree.

Built for the Hack Club Kerala JSON Parser Code Battle.

```text
random-test.json
└── root: object{8}
    ├── project: "zig-json-tree"
    ├── version: 1
    ├── active: true
    ├── owner: object{3}
    │   ├── name: "Daniel"
    │   ├── team: "hackclub-kerala"
    │   └── timezone: "Asia/Calcutta"
    └── events: array[4]
        ├── [0]: null
        ├── [1]: "started"
        ├── [2]: 42
        └── [3]: object{3}
```

## Features

- Parses JSON using only the Zig standard library.
- Prints objects, arrays, indices, keys, and scalar values as a tree.
- Uses Unicode branches: `├──`, `└──`, and `│`.
- Adds ANSI colors without dependencies.
- Enables UTF-8 console output on Windows so the tree characters render correctly.
- Optional ASCII fallback for older terminals.
- Optional boxed header, stats section, and battle footer.
- Depth limiting for large or deeply nested JSON files.
- Respects `NO_COLOR` and supports `--no-color`.
- Handles file I/O errors and JSON parse errors clearly.
- Uses allocator-managed memory and releases parsed JSON/input buffers.
- Includes a Windows launcher script: `json-tree.cmd`.

## Colors

- Branches: dim gray
- Keys and array indices: cyan
- Strings: green
- Numbers: yellow
- Booleans: magenta
- Null: dim gray
- Objects and arrays: blue
- File name: bright white

## Requirements

- Zig
- Windows, Linux, or macOS terminal with ANSI color support

This repo was developed with a bundled Zig `0.17.0-dev` compiler. If you use another Zig version, minor stdlib API adjustments may be needed.

## Build

Using Zig from your PATH:

```sh
zig build-exe main.zig -O ReleaseFast --name json-tree
```

Using the bundled compiler on Windows:

```cmd
zig.exe build-exe main.zig -O ReleaseFast --name json-tree --global-cache-dir .zig-global-cache --cache-dir .zig-cache
```

## Run

```cmd
json-tree.exe random-test.json
```

Or use the Windows launcher, which builds the executable if needed:

```cmd
json-tree.cmd random-test.json
```

## Options

```text
--help, -h          Show help
--no-color          Disable ANSI colors
--ascii             Use ASCII branches instead of Unicode
--box               Show a terminal-style header panel
--stats             Show node/type counts
--footer            Show the battle footer
--battle            Enable --box --stats --footer
--max-depth N       Stop rendering children after depth N
```

Examples:

```cmd
json-tree.exe --battle random-test.json
json-tree.exe --ascii --no-color random-test.json
json-tree.exe --max-depth 2 random-test.json
```

Battle mode adds a compact terminal UI:

```text
╔══════════════════════════════════════════════════════════════════╗
║ Zig JSON Tree Parser                                            ║
║ File: random-test.json                                          ║
╠══════════════════════════════════════════════════════════════════╣
║ Nodes: 40 | Objects: 6 | Arrays: 6 | Max depth: 4               ║
╚══════════════════════════════════════════════════════════════════╝
```

## Test File

The repo includes `random-test.json`, a varied JSON fixture containing:

- nested objects
- arrays
- mixed array values
- strings
- integers and floats
- booleans
- null values

## Error Handling

The CLI reports:

- missing or extra arguments
- file read failures
- invalid JSON parse errors
- oversized input files

Input files are capped at 64 MiB by default to avoid runaway memory use.

## Memory Safety Notes

- Uses Zig allocator-managed memory.
- Frees the input buffer after parsing.
- Calls `parsed.deinit()` for the parsed JSON tree.
- Deinitializes temporary dynamic arrays.
- Traverses the parsed JSON recursively without copying values.
- Uses buffered output for better performance.

## Planned Features

- `--max-array-items N`
- stdin support
- `--find text`
- `--paths`
- `--only path`
- optional interactive TUI mode

```text
SHIPPED BEFORE INSTALLATION
JSON tree rendered. No dependencies. No excuses.
```

## Battle Footer

Project shipped before installation.

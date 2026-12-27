# VibeLang Zig pilot for evm-benchmarks

The [manifest](../vibelang-zig.json) describes 3 regions on [the baseline](https://github.com/evmts/evm-benchmarks/tree/e64ab75618e13002fe9fc95132c0c8ea5ec85826). Each declaration expands into the existing Zig at the specified lines. This is an opt-in experiment. The ordinary build still uses the tracked Zig directly.

## Reproduce

Use Python 3.9+ and a checkout of [VibeLang Zig at 41eb0f7f](https://github.com/smithersai/vibelang-zig/tree/41eb0f7f1dfc2427eae6dc1be5583203c5cd0396). Access to the toolkit is required. Set `KIT` to that checkout and run these commands at the root of this project.

```sh
export PYTHONPATH="$KIT"
python3 -m vibelang_zig check vibelang-zig.json
python3 -m vibelang_zig recover vibelang-zig.json
python3 -m vibelang_zig render vibelang-zig.json src/main.zig | cmp - src/main.zig
(cd "$KIT" && npm ci --ignore-scripts)
python3 -m vibelang_zig measure vibelang-zig.json | node "$KIT/count.cjs"
```

## Evidence

- `src/main.zig` passed Zig 0.15.2 `ast-check`.

Both forward and reverse passes reproduced the sampled code byte for byte. A repeat pass gave the same declarations. The checks cover syntax and generation. Run the normal project tests before switching a build to generated code.

| o200k_base tokens | Raw | Without source comments |
| --- | ---: | ---: |
| Original regions | 586 | 586 |
| Unique declaration files | 86 | 86 |
| Project manifest | 332 | 332 |

The authored input including the manifest uses **168 fewer tokens**. Counts use js-tiktoken 1.0.21. They exclude these notes, tooling, prompts and generated output. Checking both representations into this branch increases repository size.

## Checks and next test

- Forms with uniqueness checks — engine.
- Reference checks — No cross-form links declared.

Drive the report header from the same engine list and test shuffled and missing rows. Reject invalid means. Startup-only engines need a separate list.

To roll back the experiment, remove `vibelang-zig.json` and this pilot directory. No project build changes are needed.

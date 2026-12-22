# Your own package

A package of the project, loaded by its name.

```
hello.sh
lib/cairn.sh          # the core, that you install below
src/
  greet/
    index.sh          # the entry of the package
    src/format.sh     # private to the package
```

In this folder, install the core:

```bash
mkdir -p lib
curl -fsSL https://github.com/squrious/cairn.sh/releases/latest/download/cairn.sh -o lib/cairn.sh
```

Then run the script:

```console
$ ./hello.sh
Hello, WORLD!
```

- `cairn::path::register ./src` registers the folder that holds the packages, so
  `require greet` finds `src/greet/index.sh`.
- `index.sh` loads its own files with a path, `require ./src/format`: the package
  works wherever its folder is.

[Writing a package](../../docs/writing-packages.md) goes on from here.

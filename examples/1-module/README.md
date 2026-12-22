# One module

The smallest project: a script, the core and one file of functions.

```
hello.sh
lib/cairn.sh      # the core, that you install below
src/greet.sh
```

In this folder, install the core:

```bash
mkdir -p lib
curl -fsSL https://github.com/squrious/cairn.sh/releases/latest/download/cairn.sh -o lib/cairn.sh
```

Then run the script, from anywhere:

```console
$ ./hello.sh
Hello, world!
$ ./hello.sh Cairn
Hello, Cairn!
```

- `hello.sh` sources the core once. The files it loads don't.
- `require ./src/greet` is relative to the file that calls it, not to the current
  directory. The `.sh` is optional.

# An external package

The previous example, with the package
[`fancy-logger`](../../packages/fancy-logger) to print the logs.

```
hello.sh
cairn_packages.txt      # the packages to install
cairn_packages.lock     # their SHA-256
cairn_packages/         # the installed packages, ignored by Git
lib/cairn.sh            # the core, that you install below
src/greet.sh
```

In this folder, install the core, then the package:

```bash
mkdir -p lib
curl -fsSL https://github.com/squrious/cairn.sh/releases/latest/download/cairn.sh -o lib/cairn.sh
bash lib/cairn.sh install
```

Then run the script:

```console
$ ./hello.sh
Hello, world!
[hello] [INFO] done
```

- `require fancy-logger` is all it takes: the package replaces `log::format`,
  which prints every line. In a terminal, the lines are colored.
- `log::set_channels "-greet"` hides the lines of `greet.sh`, but never its errors.

[Using packages](../../docs/using-packages.md) explains the list and the lock.

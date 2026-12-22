# Logging

Leveled logs on stderr, with one channel per file.

```
hello.sh          # logs on the channel hello
lib/cairn.sh      # the core, that you install below
src/greet.sh      # logs on the channel greet
```

In this folder, install the core:

```bash
mkdir -p lib
curl -fsSL https://github.com/squrious/cairn.sh/releases/latest/download/cairn.sh -o lib/cairn.sh
```

Then run the script:

```console
$ ./hello.sh
Hello, world!
hello: info: done
$ ./hello.sh -v Cairn
greet: debug: greeting Cairn
Hello, Cairn!
hello: info: done
```

- `log::channel <name>` names the channel of the file that calls it. A file
  without it logs on the channel of its caller.
- The default level is `info`: `-v` calls `log::set_level debug` to show the
  debug line of `greet.sh`.

The [API reference](../../docs/api.md#logging) describes the other functions.

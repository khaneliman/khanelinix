To get started, run the following:

```
$ nix develop
$ poetry run python -m sample_package
Hello, world!
```

For automatic loading instead of `nix develop`, review `.envrc` and `flake.nix`,
then run `direnv allow` if you trust them.

# P4TC template-value parser corpus

`run.sh` builds a driver from this tree's `tc/p4_types.c` and feeds it
`corpus.tsv`: the tokens the parser must accept, with the bytes it must store,
and the malformed forms it must refuse. Only userspace runs, so this needs no
kernel, no root and no P4TC support.

```
testsuite/p4tc/parser/run.sh            # the tree this script is in
testsuite/p4tc/parser/run.sh --tree DIR # another built tree
```

Exit status: 0 all cases match, 1 a case mismatched, 2 the tree cannot be used.
`--keep` leaves the build directory, including the parser's own messages, for
inspection; a failing run prints the mismatching cases.

## Why

A value parser can be wrong in two ways that a command-level test hides: it can
accept text it should refuse, and it can store the accepted text in the wrong
bytes. Both happened here. Release v17-rc12 fixed `bit<128>` and IPv6-mask
parsing, and the checks in `corpus.tsv` are the ones that changed behaviour, so
a later edit to the parser fails here instead of in a consumer's CI.

The two properties the corpus pins beyond the verdicts:

- **a short `bit<128>` token is right-aligned.** The digits are the low nibbles
  of the word, so `0x1` is `…0001` and not `1000…`. The pre-rc12 parser
  left-aligned it.
- **an IPv6 ternary mask is exactly `0x` and 32 digits.** A short mask used to
  read past the end of the string, which is why the expected bytes in this file
  are the whole point: the old parser accepted `::1/0x0f` and filled the mask
  from whatever followed it in memory.

`0x` followed by more than 32 digits is refused rather than truncated, and a
`bit<128>` value without the `0x` prefix is refused rather than read as hex.

## The corpus file

One case per line, tab separated:

```
type    token    expect    value bytes    mask bytes
```

`expect` is `accept` or `reject`. For an accepted token the last two fields are
the bytes the parser must write, hex encoded, in the width of the type: bits and
integers little-endian, `be`, `bit<128>`, IPv4 and IPv6 big-endian. `bit<128>`
carries no mask, so its mask bytes stay zero. A rejected token has `-` in both.

Expected bytes are written out by hand from the type's documented encoding, not
copied from the parser's output, or the file would only pin whatever the parser
does today.

## Verified against the release

Both runs on Linux x86-64 against a built tree, 24 cases:

| parser | result |
|---|---|
| `master-v17-rc12` (`add73ab9`) | 0 mismatches |
| `master-v17-rc11` (`8d5df74`, the pre-fix parser) | **10 mismatches**: the three short `bit<128>` values left-aligned, `0`/`0100`/`0ff` accepted, and four IPv6 masks accepted with bytes read past the string |

# Third-Party Licenses and Credits

## MemChecker (`ip_cores/mem_checker/`)

Authored by **Jan Marjanovic** (from the Pikes Peak / Storey Peak reference design).

```text
MIT License

Copyright (c) 2021 Jan Marjanovic

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## External Prerequisites (Not Redistributed Here)

- **Storey Peak Platform Designer reference (`system.qsys`):** DDR3 EMIF board parameters come from [ruurdk/pp-sp-reference-design](https://github.com/ruurdk/pp-sp-reference-design) (fork of Jan Marjanovic's OTMA bring-up). That repository does not carry a top-level open-source license file, so `system.qsys` is **not** redistributed here; `scripts/build.sh` reads it from your own local checkout via `REF_QSYS`.
- **FT232H JTAG driver (`libjtag_hw_otma.so`):** Built separately from [j-marjanovic/jtag-quartus-ft232h](https://github.com/j-marjanovic/jtag-quartus-ft232h) (GPL-3.0). Not included in this repository.

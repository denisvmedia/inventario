# Common password list

`common_passwords.txt.gz` is the union of two lists from
[SecLists](https://github.com/danielmiessler/SecLists) at commit
`5f007371eecc99c4a2c335b806f78cf5fc03cf57`, each entry put in the form
`passwordblocklist.Normalize` gives (Unicode NFKC without format characters,
lower case), with duplicates removed and the rest sorted. The `generate`
command in this directory builds it from the two source files; its header
names their URLs.

- `Passwords/Common-Credentials/xato-net-10-million-passwords-100000.txt`:
  the 100,000 most frequent passwords of the 10 million passwords Mark
  Burnett published (xato.net).
- `Passwords/Common-Credentials/100k-most-used-passwords-NCSC.txt`: the
  100,000 most used passwords that the UK National Cyber Security Centre
  published in April 2019, taken from Have I Been Pwned's Pwned Passwords.

SecLists is distributed under the MIT License:

```text
MIT License

Copyright (c) 2018 Daniel Miessler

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

The NCSC list contains public sector information licensed under the Open
Government Licence v3.0:
<https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/>.

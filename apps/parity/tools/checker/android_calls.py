"""The server operations the Android apps call, read from the Kotlin sources.

The reader knows the functions of `android.pass_through` in parity.toml, which send the path their caller gives
them. What each of them sends is read from its own body, so parity.toml only has their names. Every call of one
of them, and every other way to reach the server that the reader knows, has to resolve to operations. One that
does not is a problem, never a skipped line.
"""

from __future__ import annotations

import re
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field
from functools import cached_property
from itertools import groupby

from .config import Config
from .kotlin import Function, KotlinFile, Parameter, kotlin
from .problem import Problem
from .server import METHODS, OPERATION, Match, Request, Segment, Server, Unknown, Word, server
from .source import Argument
from .tree import CONFIG, SWAGGER, Tree, inside

MARK = "parity-ops:"
INHERITED = ("the method the caller gives",)
# Names that Kotlin, Android and JSON objects use too. A call of one counts only when its receiver or its path shows the server.
LIBRARY_NAMES = frozenset({"remove", "send"})
_RAW_CLIENT = re.compile(
    r"\bRequest\.Builder\(|\bOkHttpClient\b|\bHttp(?:s)?URLConnection\b|\bHttpClient\b|\bDownloadManager\b"
    r"|\bURL\(|\.(?:newCall|newWebSocket|openConnection|openStream|loadUrl)\(")
_SENT_ADDRESS = re.compile(r"\bbase\.(?:resolve|newBuilder)\(|\bendpoint\.download\(")
_SCOPE = re.compile(r"\bwith\s*(?=\()|\??\.\s*(?:run|apply)\s*(?=\{)")
_UNKNOWN_TYPE = "?"
# What stands before a dot or `::`: a word, or an expression when the group is empty.
_RECEIVER = re.compile(r"(?:(\w+)|(?<=[)\]}\"]))(?:\s*(?:!!)?\s*\??\.\s*|(?:!!)?::)$")
_IF = re.compile(r"if\s*(?=\()")
_METHOD_AFTER = re.compile(r'\s*,\s*(?=")')
_COMMENT_STEP = "put a comment on the line above the call that names every operation it reaches:"
_NEXT_STEP = f"Write the path as literals, or {_COMMENT_STEP}\n  // {MARK} METHOD /path, METHOD /path"


@dataclass(frozen=True)
class Site:
    """One place in the code that reaches the server."""
    path: str
    line: int
    operations: frozenset[str]
    symbol: str  # the outermost function around it


@dataclass
class Calls:
    sites: list[Site] = field(default_factory=list)
    problems: list[Problem] = field(default_factory=list)

    @property
    def operations(self) -> dict[str, list[Site]]:
        found: dict[str, list[Site]] = {}
        for site in self.sites:
            for operation in site.operations:
                found.setdefault(operation, []).append(site)
        return dict(sorted(found.items()))


@dataclass(frozen=True)
class Sender:
    """A function that sends the path its caller gives it."""
    entry: str
    file: KotlinFile
    function: Function
    owner: str  # the type it belongs to; empty for a function that needs no receiver
    path: Parameter

    @property
    def index(self) -> int:
        return self.function.parameters.index(self.path)

    @property
    def default_method(self) -> tuple[str, ...] | None:
        """The method a caller gets who names none. None when the function has no method parameter."""
        method = self.function.parameter("method")
        if not method:
            return None
        literal = method.default and self.file.literal(method.default.start, method.default.end)
        return (literal.value,) if literal and literal.value in METHODS else ()


def _takes(function: Function, arguments: list[Argument], trailing: bool) -> bool:
    parameters, given = function.parameters, len(arguments) + trailing
    return sum(not p.default and not p.vararg for p in parameters) <= given and (given <= len(parameters) or any(p.vararg for p in parameters))


class _Unreadable(Exception):
    def __init__(self, found: str, todo: str = _NEXT_STEP, unknown: bool = False):
        super().__init__(found)
        self.todo = todo
        self.unknown = unknown  # the server has no such operation


@dataclass(frozen=True)
class _Call:
    file: KotlinFile
    offset: int
    sender: Sender
    arguments: tuple[Argument, ...]
    end: int


class AndroidCalls:
    def __init__(self, tree: Tree, config: Config):
        self.config = config.android
        self.server: Server = server(tree.files[SWAGGER])
        self.files = [kotlin(name, tree.files[name]) for name in tree.under(self.config.sources, ".kt")]
        read = [*self.config.sources, *self.config.tests]
        self.unread = tree.under([self.config.root], ".java") + [
            name for name in tree.under([self.config.root], ".kt") if not inside(name, read)]
        self.problems: list[Problem] = []
        self.root = self._find(self.config.url)
        self.senders = [sender for entry in self.config.pass_through if (sender := self._find(entry))]
        self.functions = [*([self.root] if self.root else []), *self.senders]
        self._sent: dict[str, tuple[Request, ...]] = {}
        self._read: dict[str, list[_Call]] = {}

    def read(self) -> Calls:
        if not self.root:
            return Calls([], self.problems)
        for sender in self.senders:
            try:
                self._requests_of(sender)
            except _Unreadable as error:
                self.problems.append(Problem(
                    "E-OP-UNREADABLE", CONFIG, 0, f"pass_through has {sender.entry}. {error}",
                    "Fix the name, or remove the entry when the function no longer sends the path of its caller."))
        for name in self.unread:
            self.problems.append(Problem(
                "E-OP-UNREADABLE", name, 0, "The checker does not read this file.",
                f"It reads Kotlin in android.sources and android.tests of {CONFIG}. Add the directory there, and write Java code in Kotlin."))
        sites = [site for file in self.files for site in self._sites(file)]
        return Calls(sites, self.problems)

    # ---- the functions that pass a path through

    def _find(self, entry: str) -> Sender | None:
        """Finds `File.kt#function` or `File.kt#function(parameter)`."""
        m = re.fullmatch(r"([\w/]+\.kt)#(\w+)(?:\((\w+)\))?", entry)
        where, name, parameter = m.groups() if m else ("", "", None)
        found = []
        for file in self.files:
            if not f"/{file.path}".endswith(f"/{where}"):
                continue
            for function in file.functions:
                path = self._path_parameter(function, parameter) if function.name == name else None
                if path:
                    owner = function.receiver or next(iter(reversed(file.classes_around(function.offset))), "")
                    found.append(Sender(entry, file, function, owner, path))
        if len(found) == 1:
            return found[0]
        self.problems.append(Problem(
            "E-OP-UNREADABLE", CONFIG, 0,
            f"[android] names the function {entry}, and the sources have {len(found) or 'no'} such function{'s' * (len(found) > 1)} with a path.",
            "Write it as File.kt#function. The path is its `vararg` text parameter, its Array<String>, or the parameter named in brackets: "
            "File.kt#function(parameter)."))
        return None

    @staticmethod
    def _path_parameter(function: Function, name: str | None) -> Parameter | None:
        if name:
            return function.parameter(name)
        texts = [p for p in function.parameters if (p.vararg and p.type == "String") or p.type == "Array<String>"]
        texts += [p for p in function.parameters if p.type == "String" and p.name == "path"]
        return texts[0] if texts else None

    def _requests_of(self, sender: Sender) -> tuple[Request, ...]:
        if sender == self.root:
            return (Request((), (Unknown.PATH,)),)
        if sender.entry not in self._sent:
            self._sent[sender.entry] = ()  # a function that calls itself adds nothing
            found = []
            start, end = sender.function.body
            for call in self._calls(sender.file):
                if start <= call.offset < end:
                    found += [r for r in self._requests(call) if Unknown.PATH in r.segments]
            if not found:
                raise _Unreadable(f'It does not send its parameter "{sender.path.name}".')
            self._sent[sender.entry] = tuple(dict.fromkeys(found))
        return self._sent[sender.entry]

    # ---- finding calls

    @cached_property
    def _by_name(self) -> dict[str, list[Sender]]:
        found: dict[str, list[Sender]] = {}
        for sender in self.functions:
            found.setdefault(sender.function.name, []).append(sender)
        return found

    @cached_property
    def _namesakes(self) -> dict[str, list[tuple[KotlinFile, Function]]]:
        """The functions of the sources that have the name of a sending function and are none."""
        senders = {(s.file.path, s.function.offset) for s in self.functions}
        found: dict[str, list[tuple[KotlinFile, Function]]] = {}
        for file in self.files:
            for f in file.functions:
                if f.name in self._by_name and (file.path, f.offset) not in senders:
                    found.setdefault(f.name, []).append((file, f))
        return found

    @cached_property
    def _types(self) -> dict[str, set[str]]:
        """What variables are, for the types that send: `api: InventoryApi`, `val api = InventoryApi(...)`, `val office = it.connection`."""
        owners = "|".join(sorted({s.owner for s in self.functions if s.owner}))
        declared = re.compile(rf"\b(\w+)\s*:\s*({owners})\b|\bva[lr]\s+(\w+)\s*=\s*({owners})\(")
        alias = re.compile(r"\bva[lr]\s+(\w+)\s*=\s*(?:[\w.?()!]*\.)?(\w+)(?:!!)?[ \t]*(?:\?:[^\n]*)?\n")
        types: dict[str, set[str]] = {}
        for file in self.files:
            for m in declared.finditer(file.code):
                types.setdefault(m.group(1) or m.group(3), set()).add(m.group(2) or m.group(4))
        known = {name: set(owners) for name, owners in types.items()}
        for file in self.files:
            for m in alias.finditer(file.code):
                if m.group(2) in known:
                    types.setdefault(m.group(1), set()).update(known[m.group(2)])
        return types

    def _calls(self, file: KotlinFile) -> list[_Call]:
        if file.path not in self._read:
            self._read[file.path] = list(self._find_calls(file))
        return self._read[file.path]

    def _find_calls(self, file: KotlinFile) -> Iterator[_Call]:
        names = "|".join(sorted(self._by_name))
        declared = {f.offset for f in file.functions}
        for m in re.finditer(rf"(?<![\w`])({names})\s*(?:<[^<>()]*>)?(?=\()", file.code):
            if m.start() in declared:
                continue
            arguments, end = file.arguments(m.end())
            trailing = bool(re.compile(r"\s*\{").match(file.code, end))
            if sender := self._sender(file, m.start(), m.group(1), arguments, trailing):
                yield _Call(file, m.start(), sender, tuple(arguments), end)

    def _sender(self, file: KotlinFile, offset: int, name: str, arguments: list[Argument], trailing: bool) -> Sender | None:
        """Which function of the list a call means. None when it means another one of the same name."""
        options = [s for s in self._by_name[name] if not s.function.private or s.file is file]
        kind = self._receiver(file, offset)
        if kind is None:
            around = {f.receiver for f in file.around(offset)} | set(file.classes_around(offset)) | self._scopes(file, offset)
            typed = [s for s in options if not s.owner or s.owner in around]
        elif kind:
            typed = [s for s in options if s.owner in kind]
        else:
            typed = []
        if typed:
            overloaded = any(f.name == name and f != typed[0].function for f in typed[0].file.functions)
            return None if overloaded and not _takes(typed[0].function, arguments, trailing) else typed[0]
        options = [s for s in options if s.owner]
        if self._means_another(file, offset, name, lambda f: _takes(f, arguments, trailing)):
            options = [s for s in options if self._starts_like_a_path(file, s, arguments)]
        return options[0] if options else None

    def _means_another(self, file: KotlinFile, offset: int, name: str, fits: Callable[[Function], bool]) -> bool:
        """Whether something else with this name can be meant at the offset. When nothing else is known, it is a call to read."""
        if name in LIBRARY_NAMES:
            return True
        namesakes = self._namesakes.get(name, [])
        receiver = _RECEIVER.search(file.code, max(0, offset - 80), offset)
        if receiver and receiver.group(1) != "this":
            return any(receiver.group(1) in other.classes_around(f.offset) for other, f in namesakes)
        if _UNKNOWN_TYPE in self._scopes(file, offset):
            return False
        if re.search(rf"\b{name}\s*:\s*(?:@\w+\s+)*(?:suspend\s*)?\(|\bva[lr]\s+{name}\b", file.code):
            return True  # a parameter or a variable that holds a function
        return any(other is file and fits(f) for other, f in namesakes)

    def _receiver(self, file: KotlinFile, offset: int) -> set[str] | None:
        """The sending types the receiver of a call can have. None without a receiver, empty when it is not known."""
        before = file.code[max(0, offset - 300):offset]
        if not (m := re.search(r"(?:(\w+)|(\)))\s*(?:!!)?\s*\??\.\s*$", before)):
            return set() if re.search(r"\.\s*$", before) else None
        if m.group(1) == "this":
            return None
        if m.group(1):
            return self._types.get(m.group(1), set())
        opening, depth = offset - len(before) + m.start(2), 1
        while depth and opening:
            opening -= 1
            depth += (file.code[opening] == ")") - (file.code[opening] == "(")
        made = re.search(r"(\w+)$", file.code[max(0, opening - 80):opening])
        return {made.group(1)} & {s.owner for s in self.senders} if made else set()

    def _scopes(self, file: KotlinFile, offset: int) -> set[str]:
        """The types that the blocks around a call give it: `with(api) { ... }`, `api.run { ... }`, `api.apply { ... }`."""
        found: set[str] = set()
        for m in _SCOPE.finditer(file.code, 0, offset):
            subject, block = m.start(), m.end()
            if file.code[block] == "(":
                block = file.arguments(block)[1]
                subject = block - 1
            if re.compile(r"\s*\{").match(file.code, block) and block <= offset < file.closed(block):
                word = re.search(r"(\w+)[\s!]*$", file.code[max(0, subject - 80):subject])
                found |= self._types.get(word.group(1) if word else "", {_UNKNOWN_TYPE})
        return found

    def _starts_like_a_path(self, file: KotlinFile, sender: Sender, arguments: list[Argument]) -> bool:
        """Whether the arguments of a call that can mean something else are a path of the server.

        One computed value in the first place is not taken for a path. For `remove` it is the key of a map, and the server
        deletes nothing at a path of one segment.
        """
        if any(a.name == sender.path.name for a in arguments):
            return True
        plain = [a for a in arguments if a.name is None]
        given = plain[sender.index:] if sender.path.vararg else plain[sender.index:sender.index + 1]
        if not given:
            return False
        first = file.literal(given[0].start, given[0].end)
        if first and first.value is not None:
            return first.value in self.server.roots
        # The functions of libraries have one parameter, so an argument after others is not theirs.
        after_others = sender.index > 0 and sender.function.name in LIBRARY_NAMES
        return after_others or len(given) > 1 or file.code[given[0].start] == "*"

    # ---- reading one call

    def _own(self, file: KotlinFile, offset: int) -> list[Sender]:
        """The functions of the list around the offset."""
        around = {f.offset for f in file.around(offset)}
        return [s for s in self.senders if s.file is file and s.function.offset in around]

    def _requests(self, call: _Call) -> list[Request]:
        path = self._path(call)
        method = self._method(call)
        requests = []
        for sent in self._requests_of(call.sender):
            segments: list[Segment] = []
            for segment in sent.segments:
                segments += path if segment is Unknown.PATH else [segment]
            requests.append(Request(method if sent.methods in (INHERITED, ()) else sent.methods, tuple(segments)))
        return requests

    def _path(self, call: _Call) -> list[Segment]:
        plain = [a for a in call.arguments if a.name is None]
        named = [a for a in call.arguments if a.name == call.sender.path.name]
        index = call.sender.index
        given = named or (plain[index:] if call.sender.path.vararg else plain[index:index + 1])
        if not given:
            raise _Unreadable("It has no path.")
        spread = (bool(named) and call.sender.path.vararg) or call.sender.path.type == "Array<String>"
        return [segment for a in given for segment in self._segments(call.file, a.start, a.end, spread)]

    def _segments(self, file: KotlinFile, start: int, end: int, spread: bool) -> list[Segment]:
        if file.code[start] == "*":
            start, spread = start + 1, True
        text = file.code[start:end].strip()
        if any(text == s.path.name for s in self._own(file, start)):
            return [Unknown.PATH]
        if spread:
            if m := re.compile(r"arrayOf\s*(?=\()").match(file.code, start):
                values, after = file.arguments(m.end())
                if after == end:
                    return [segment for v in values for segment in self._segments(file, v.start, v.end, False)]
            return [Unknown.REST]
        words = self._words(file, start, end)
        for word in words:
            if "/" in word:
                raise _Unreadable(f'The segment "{word}" has a slash, which the app sends as %2F. Give each segment as an argument of its own.')
        return [Word(words) if words else Unknown.NAME if re.fullmatch(r"\w+", text) else Unknown.VALUE]

    def _words(self, file: KotlinFile, start: int, end: int) -> tuple[str, ...]:
        """The texts an expression can be: a literal, a constant, or both sides of an if. Empty when it is a value."""
        if literal := file.literal(start, end):
            return (literal.value,) if literal.value is not None else ()
        text = file.code[start:end]
        if re.fullmatch(r"\w+", text):
            everywhere = {f.constants[text] for f in self.files if text in f.constants}
            known = file.constants.get(text) or (everywhere.pop() if len(everywhere) == 1 else None)
            return (known,) if known else ()
        if m := _IF.match(file.code, start, end):
            _, after = file.arguments(m.end())
            other = re.compile(r"\selse\s+").search(file.code, after, end)
            if other:
                sides = [self._words(file, *self._trim(file, a, b)) for a, b in ((after, other.start()), (other.end(), end))]
                return sides[0] + sides[1] if all(sides) else ()
        return ()

    @staticmethod
    def _trim(file: KotlinFile, start: int, end: int) -> tuple[int, int]:
        text = file.code[start:end]
        return start + len(text) - len(text.lstrip()), end - len(text) + len(text.rstrip())

    def _method(self, call: _Call) -> tuple[str, ...]:
        file, own = call.file, self._own(call.file, call.offset)
        inherits = any(s.function.parameter("method") for s in own)
        if call.sender == self.root:
            # The address is made first; the method is the next argument of the function around it, or comes later.
            if m := _METHOD_AFTER.match(file.code, call.end):
                literal = file.literals.get(m.end())
                return (literal.value,) if literal and literal.value in METHODS else ()
            return INHERITED if inherits else ()
        given = next((a for a in call.arguments if a.name == "method"), None)
        if not given:
            return call.sender.default_method or ()
        if inherits and file.code[given.start:given.end] == "method":
            return INHERITED
        words = self._words(file, given.start, given.end)
        if not words or set(words) - set(METHODS):
            raise _Unreadable(f"The method is `{file.text[given.start:given.end]}`, which is not a literal.")
        return words

    # ---- from calls to operations

    def _sites(self, file: KotlinFile) -> Iterator[Site]:
        used: set[int] = set()
        for line, calls in groupby(self._calls(file), key=lambda call: file.line(call.offset)):
            yield from self._line(file, line, list(calls), used)
        yield from self._sent_addresses(file, used)
        self._hidden_calls(file)
        for line in sorted(set(self._comments(file)) - used):
            self._unreadable(file, line, f"This {MARK} comment stands above no call.", "Put it on the line right above the call, or remove it.")
        if file.text.count(MARK) != len(self._comments(file)):
            line = next(n for n, text in enumerate(file.text.split("\n"), 1) if MARK in text and MARK not in file.comments.get(n, ""))
            self._unreadable(file, line, f"{MARK} is only read from a // comment on a line of its own.", "Move it to such a line.")

    def _line(self, file: KotlinFile, line: int, calls: list[_Call], used: set[int]) -> Iterator[Site]:
        """The calls of one line. They share the comment above it."""
        comment = self._comment(file, line, used)
        named: set[str] | None = set()
        try:
            named = self._named(comment) if comment is not None else set()
        except _Unreadable as error:
            self._report(file, line, error)
            return
        needed, left = False, set(named or ())
        for call in calls:
            try:
                requests = self._requests(call)
                if any(Unknown.PATH in request.segments for request in requests):
                    continue  # the body of a function of the list; its callers are the calls
                exact, unclear = self._operations(requests)
                needed |= bool(unclear)
                if named is None:
                    needed = True
                    continue
                found = exact | self._fitting(unclear, named, comment is not None)
            except _Unreadable as error:
                shown = " ".join(file.text[call.offset:call.end].split())
                self._report(file, line, error, f"{shown[:140]}{'…' * (len(shown) > 140)}\n")
                left, needed = set(), True
                continue
            left -= found
            if named and unclear:
                self._forgotten(file, line, unclear, named)
            yield Site(file.path, line, frozenset(found), self._symbol(file, call.offset))
        if comment is not None and not needed:
            self._unreadable(file, line, f"The {MARK} comment above this line is not needed: the call can be read without it.", "Remove the comment.")
        elif left:
            self._unreadable(file, line, f"The {MARK} comment names {', '.join(sorted(left))}, which this line cannot send.",
                             "Remove it from the comment, or fix the path.")

    def _operations(self, requests: list[Request]) -> tuple[set[str], list[Request]]:
        """The operations the code spells out, and the requests it does not."""
        found: set[str] = set()
        unclear = []
        for variant in [v for request in requests for v in request.variants()]:
            exact = self.server.matching(variant)
            if len({operation.split(" ")[0] for operation in exact}) == 1:
                found |= exact
            else:
                unclear.append(variant)
        return found, unclear

    def _fitting(self, unclear: list[Request], named: set[str], commented: bool) -> set[str]:
        """What the comment says about the requests the code does not spell out."""
        found: set[str] = set()
        for request in unclear:
            if not commented:
                self._explain(request)
            fitting = self.server.matching(request, Match.ANY) & named
            if not fitting:
                raise _Unreadable(f"The {MARK} comment names no operation that fits {request}.")
            found |= fitting
        return found

    def _forgotten(self, file: KotlinFile, line: int, unclear: list[Request], named: set[str]) -> None:
        """Looks for an operation the comment leaves out, although the file has a text for every variable of the call."""
        paths = [(call.offset, call.end) for call in self._calls(file)]
        texts = {text.value: text.start for text in file.literals.values() if not any(start <= text.start < end for start, end in paths)}
        for request in unclear:
            for operation in sorted(self.server.matching(request, Match.ANY) - named):
                parts = operation.split("/")[1:]
                words = [part for part, segment in zip(parts, request.segments, strict=False) if segment is Unknown.NAME and not part.startswith("{")]
                if words and len(parts) == len(request.segments) and all(word in texts for word in words):
                    self._unreadable(
                        file, line, f'The {MARK} comment does not name {operation}, and line {file.line(texts[words[0]])} has the text "{words[0]}".',
                        "Add the operation to the comment if this call can send it. If it cannot, write the word in the call as a literal.")

    def _explain(self, request: Request) -> None:
        candidates = sorted(self.server.matching(request, Match.VALUES))
        if not candidates:
            similar = sorted(self.server.matching(request, Match.ANY))
            hint = f"\nOnly {similar[0]} is similar, with a parameter where this has a word." if similar else ""
            raise _Unreadable(f"It sends {request}, and {SWAGGER} has no such operation.{hint}", unknown=True)
        if self.server.matching(request):
            why, fix = "the code does not tell the method", "Name the method next to the address"
        else:
            why, fix = "a value stands where the server has a fixed word", "Write the word as a literal"
        comment = f"// {MARK} " + ", ".join(candidates[:6]) + ", ..." * (len(candidates) > 6)
        raise _Unreadable(f"It sends {request}, and {why}.", f"{fix}, or {_COMMENT_STEP}\n  {comment}")

    def _named(self, comment: str) -> set[str] | None:
        """The operations a comment names. None for `none, <why>`."""
        if m := re.fullmatch(r"none\b[\s,:.]*(.*)", comment):
            if not m.group(1):
                raise _Unreadable(f'The comment "{MARK} none" needs a reason after it.')
            return None
        named = {part.strip() for part in comment.split(",")}
        for part in sorted(named):
            if not OPERATION.fullmatch(part):
                raise _Unreadable(f'The {MARK} comment has "{part}", which is not METHOD /path.')
            if part not in self.server.operations:
                raise _Unreadable(f"The {MARK} comment names {part}, and {SWAGGER} has no such operation.", unknown=True)
        return named

    def _comments(self, file: KotlinFile) -> dict[int, str]:
        return {line: text for line, text in file.comments.items() if MARK in text}

    def _comment(self, file: KotlinFile, line: int, used: set[int]) -> str | None:
        """What follows the mark in the // lines right above the line."""
        parts: list[str] = []
        above = line - 1
        while above in file.comments:
            text = file.comments[above]
            parts.insert(0, text.split(MARK, 1)[-1].strip())
            if MARK in text:
                used.add(above)
                return " ".join(parts)
            above -= 1
        return None

    def _sent_addresses(self, file: KotlinFile, used: set[int]) -> Iterator[Site]:
        """Places that use an address which is not built from segments. Only a comment can say what is behind it."""
        if self.root and self.root.file is file:
            return
        found = [(m.start(), "An address that the server sent is opened here") for m in _SENT_ADDRESS.finditer(file.code)]
        written = re.compile(rf"api/v1/|/(?:{'|'.join(map(re.escape, sorted(self.server.roots)))})/")
        found += [(text.start, "A path of the server is written in one text here") for text in file.literals.values()
                  if written.search(file.text, text.start, text.end)]
        for offset, what in sorted(found):
            line = file.line(offset)
            comment = self._comment(file, line, used)
            try:
                named = self._named(comment) if comment is not None else set()
            except _Unreadable as error:
                self._report(file, line, error)
                continue
            if named:
                yield Site(file.path, line, frozenset(named), self._symbol(file, offset))
            elif comment is None:
                self._unreadable(file, line, f"{what}, and nothing says which operations are behind it.",
                                 f"{_COMMENT_STEP.capitalize()}\n  // {MARK} GET /path\n"
                                 f"If the app does not call it, write: // {MARK} none, and the reason")

    def _hidden_calls(self, file: KotlinFile) -> None:
        """Ways to reach the server that leave no call to read."""
        names = "|".join(sorted(self._by_name))
        owners = {s.owner for s in self.senders}
        for m in re.finditer(rf"::({names})\b(?!\()", file.code):
            before = _RECEIVER.search(file.code, max(0, m.start() - 80), m.start(1))
            receiver = (before.group(1) or "") if before else ""
            if before and receiver != "this":
                types = {receiver} & owners | self._types.get(receiver, set())
            else:
                types = {*file.classes_around(m.start()), *(f.receiver for f in file.around(m.start())), *self._scopes(file, m.start())}
            sends = any(s.owner in types for s in self._by_name[m.group(1)] if not s.function.private or s.file is file)
            if sends or not self._means_another(file, m.start(1), m.group(1), lambda _: True):
                self._unreadable(file, file.line(m.start()), f"`{receiver}{m.group()}` hands the function on without its path.",
                                 "Call it in a lambda, with the path in the call.")
        if not any(f"/{file.path}".endswith(f"/{name}") for name in self.config.network):
            for m in _RAW_CLIENT.finditer(file.code):
                self._unreadable(file, file.line(m.start()), f"`{m.group().strip('.(')}` opens a connection of its own, which the checker cannot follow.",
                                 f"Send the request through one of the functions in pass_through of {CONFIG}.\n"
                                 f"A new file with the client of the app belongs in android.network there.")

    def _symbol(self, file: KotlinFile, offset: int) -> str:
        around = file.around(offset)
        name = around[0].name if around else next(iter(file.classes_around(offset)), "")
        return f"{file.path.rsplit('/', 1)[-1]}#{name}" if name else ""

    def _report(self, file: KotlinFile, line: int, error: _Unreadable, call: str = "") -> None:
        if error.unknown:
            self.problems.append(Problem(
                "E-OP-UNKNOWN", file.path, line, f"{call}{error}",
                f"Fix the path or the method. If the server gained the operation, run `make swagger-backend` to update {SWAGGER}.\n"
                f"If a word in the path is the value of a parameter, say so above the call: // {MARK} METHOD /path/{{parameter}}"))
        else:
            self._unreadable(file, line, f"{call}{error}", error.todo)

    def _unreadable(self, file: KotlinFile, line: int, found: str, todo: str = _NEXT_STEP) -> None:
        self.problems.append(Problem("E-OP-UNREADABLE", file.path, line, found, todo))


def read_android_calls(tree: Tree, config: Config) -> Calls:
    return AndroidCalls(tree, config).read()

#!/usr/bin/env python3
"""Heme UI lint: symbol and argument-label check for the SwiftUI files the Linux check cannot compile.

Run (tree-sitter-swift comes with the Graphify venv):
    /home/user/.graphify-venv/bin/python -I ui_lint.py [--app DIR] [--files FILES_TXT] [--calibrate] [--all]
      --app DIR        the GenSpot source folder (default: ../GenSpot next to this script)
      --files TXT      linux_check's $W/logs/files.txt (lines "compiled  X" / "skipped   X").
                       Without it, a file counts as UI when it imports a module the Linux check lacks.
      --calibrate      also lint the compiled files (they build on Linux, so every finding there
                       is a lint bug) and print the count
      --old DIR        an older copy of GenSpot (e.g. ../sync_stage/GenSpot): lists framework names
                       used in the UI files now that appear nowhere in DIR (check those against Apple docs)

What it checks, for every use that resolves to a name the APP declares:
  label    TypeName(...), TypeName.member(...), x.member(...), bare member(...) calls: the argument
           labels match one overload (explicit init / func / enum case) or the struct's memberwise
           init, and no required argument is missing (trailing closures included).
  member   x.member / TypeName.member where x's type is an app type known completely (no framework
           superclass or protocol that could add members): the member exists.
  onchange .onChange(of:) with a one-parameter closure (deprecated in iOS 17: a warning).
  ios18    APIs newer than iOS 17 (MeshGradient, @Entry, Tab(, onScrollGeometryChange,
           navigationTransition, ScrollPosition, ...).
  intconv  Int(...) / Int32(...) of a non-literal value in a view with no isFinite check in the
           same function (Int(.nan) or Int(.infinity) crashes).
  parse    tree-sitter ERROR / MISSING nodes (syntax errors, unbalanced braces).
  member   (bare names) a lowercase name used in an expression is declared somewhere visible: a local,
           a parameter, a member of the enclosing type or its extensions, or an app global.
  tests    a static member of a SwiftUI View used by GenSpotTests is `nonisolated` (or the test is
           @MainActor): the Linux check copies such members into a plain enum and cannot see this.
  --old    names in the UI files that an older copy never used and the app does not declare.

Calibration: on the Linux-compiled files (which build) the lint must report 0 label/member/parse
findings. Names in FRAMEWORK_NAMES / FRAMEWORK_GLOBALS were added because each gave a false finding.

It cannot judge (left to Xcode): types and type inference (argument types, generic constraints,
result builders), framework (SwiftUI/UIKit/SceneKit/ARKit) labels and members, members reached
through closure parameters or values whose type is inferred from a framework call, access
control, actor isolation / Sendable, availability of framework APIs other than the short list,
and overload ambiguity.
"""
import os, re, sys, argparse
from collections import defaultdict

import tree_sitter_swift as tss
from tree_sitter import Language, Parser

PARSER = Parser(Language(tss.language()))

# Protocols and superclasses whose added members the lint knows (closed world).
KNOWN_PROTOS = {
    'Equatable': [], 'Hashable': ['hashValue', 'hash'], 'Codable': [], 'Decodable': [], 'Encodable': ['encode'],
    'Identifiable': ['id'], 'CaseIterable': ['allCases'], 'Sendable': [], 'Comparable': [],
    'CustomStringConvertible': ['description'], 'CustomDebugStringConvertible': ['debugDescription'],
    'Error': ['localizedDescription'], 'LocalizedError': ['localizedDescription', 'errorDescription',
    'failureReason', 'recoverySuggestion', 'helpAnchor'], 'ObservableObject': ['objectWillChange'],
    'CodingKey': ['stringValue', 'intValue'], 'RawRepresentable': ['rawValue'],
    'String': [], 'Int': [], 'Double': [], 'Float': [], 'UInt8': [], 'Int32': [], 'Character': [],
    'AnyObject': [], 'Hashable & Sendable': [],
}
RAW_TYPES = {'String', 'Int', 'Double', 'Float', 'UInt8', 'Int32', 'Character', 'UInt', 'Int8', 'Int16', 'Int64'}
# Property wrappers whose wrapped property needs no argument in the memberwise init.
DEFAULT_WRAPPERS = {'Environment', 'EnvironmentObject', 'FocusState', 'Namespace', 'GestureState',
                    'AppStorage', 'SceneStorage', 'ScaledMetric', 'Query', 'AccessibilityFocusState'}
NON_WRAPPER_ATTRS = {'available', 'MainActor', 'objc', 'ViewBuilder', 'discardableResult', 'inlinable',
                     'usableFromInline', 'Published', 'preconcurrency', 'nonobjc', 'IBOutlet', 'IBAction',
                     'escaping', 'autoclosure', 'Sendable', 'frozen', 'ToolbarContentBuilder',
                     'SceneBuilder', 'ChartContentBuilder', 'CommandsBuilder'}
# Names the app declares that SwiftUI / Foundation / the standard library also declare: a call with
# an unknown receiver is not checked by name for these (calibration: each one gave a false finding).
FRAMEWORK_NAMES = {
    'move', 'decode', 'sorted', 'contains', 'joined', 'draw', 'run', 'remove', 'write', 'removeAll',
    'stop', 'predictions', 'clamped',     # Path.move(to:), JSONDecoder.decode, Sequence.sorted(by:),
    # GraphicsContext.draw, MainActor.run, Data.write(to:), RoomCaptureSession.stop, MLModel.predictions,
    # SIMD.clamped(lowerBound:upperBound:) ... (each one gave a false finding during calibration)
}
# Parents under which a simple_identifier is not a name being looked up.
IDENT_SKIP_PARENTS = {'navigation_suffix', 'value_argument_label', 'pattern', 'parameter', 'function_declaration',
    'enum_entry', 'class_declaration', 'property_declaration', 'lambda_parameter', 'lambda_function_type_parameters',
    'import_declaration', 'identifier', 'type_identifier', 'user_type', 'value_binding_pattern', 'switch_pattern',
    'protocol_function_declaration', 'typealias_declaration', 'call_suffix', 'tuple_type_item', 'capture_list_item',
    'attribute', 'inheritance_specifier', 'precedence_group_declaration', 'operator_declaration', 'enum_type_parameters',
    'protocol_property_declaration', 'associatedtype_declaration', 'type_parameter', 'tuple_expression_item_label',
    'key_path_expression', 'macro_invocation', 'statement_label', 'getter_specifier', 'setter_specifier',
    'didset_clause', 'willset_clause', 'computed_setter', 'computed_modify', 'if_statement', 'guard_statement',
    'for_statement', 'while_statement', 'catch_block', 'deinit_declaration', 'subscript_declaration'}
# Free functions / values from Swift, Foundation, SwiftUI, CoreGraphics, simd, Dispatch the app uses bare.
FRAMEWORK_GLOBALS = {
    'self', 'super', 'newValue', 'oldValue', 'error', 'nil', 'true', 'false', 'print', 'debugPrint', 'min', 'max',
    'abs', 'sqrt', 'pow', 'exp', 'log', 'log10', 'log2', 'sin', 'cos', 'tan', 'asin', 'acos', 'atan', 'atan2',
    'hypot', 'floor', 'ceil', 'round', 'fmod', 'zip', 'stride', 'swap', 'assert', 'assertionFailure',
    'precondition', 'preconditionFailure', 'fatalError', 'type', 'withAnimation', 'withTransaction',
    'withCheckedContinuation', 'withCheckedThrowingContinuation', 'withTaskGroup', 'withThrowingTaskGroup',
    'repeatElement', 'sequence', 'numericCast', 'unsafeBitCast', 'withUnsafeBytes', 'withUnsafeMutableBytes',
    'withExtendedLifetime', 'dump', 'simd_normalize', 'simd_length', 'simd_dot', 'simd_cross', 'simd_distance',
    'simd_quatf', 'simd_float4x4', 'simd_make_float3', 'simd_mix', 'simd_clamp', 'simd_float3', 'simd_float4',
    'normalize', 'length', 'dot', 'cross', 'distance', 'mix', 'clamp', 'expm1', 'log1p', 'cbrt', 'erf', 'erfc',
    'tanh', 'sinh', 'cosh', 'exp2', 'trunc', 'copysign', 'fabs', 'nextafter', 'arc4random_uniform', 'lround',
    'llround', 'remainder', 'isnan', 'isinf', 'pi', 'kCFBooleanTrue', 'autoreleasepool', 'objc_sync_enter',
    'objc_sync_exit', 'debugLog', 'os_log', 'deg2rad', 'getenv', 'exit', 'usleep', 'sleep', 'strlen', 'memcpy',
    'readLine', 'some', 'any', 'async', 'await', 'try', 'inout', 'withMutableCopy', 'isKnownUniquelyReferenced',
    'unsafeDowncast', 'id', 'convert', 'sign', 'signum', 'fma', 'modf', 'ldexp', 'frexp', 'scalbn', 'logb',
    'nearbyint', 'rint', 'fdim', 'fmax', 'fmin', 'hypotf', 'sqrtf', 'atan2f', 'cosf', 'sinf', 'powf',
    'NSLocalizedString', 'String', 'UIAccessibility', 'defer', 'kCLLocationAccuracyKilometer',
}
IOS18 = [r'\bMeshGradient\b', r'@Entry\b', r'^\s*Tab\(', r'\bTab\s*\(\s*"', r'\.onScrollGeometryChange\b',
         r'\.navigationTransition\b', r'\bScrollPosition\b', r'\.matchedTransitionSource\b',
         r'\.onScrollPhaseChange\b', r'\.onScrollVisibilityChange\b', r'\bTextRenderer\b',
         r'\.containerValue\b', r'\bForEach\(subviews', r'\bGroup\(subviews', r'@Previewable\b',
         r'\.presentationSizing\b', r'\.windowResizeBehavior\b', r'\.handGestureShortcut\b',
         r'\.scrollPosition\(\s*\$\w+\s*\)', r'\bTabSection\b', r'\.tabViewStyle\(\.sidebarAdaptable',
         r'\.symbolEffect\(\.(wiggle|rotate|breathe)', r'\.contentMargins\(.*for:\s*\.scrollIndicators\)']
TYPE_NODES = {'user_type', 'optional_type', 'array_type', 'dictionary_type', 'tuple_type', 'function_type',
              'opaque_type', 'existential_type', 'metatype', 'implicitly_unwrapped_type', 'protocol_composition_type'}


def txt(src, n):
    return src[n.start_byte:n.end_byte].decode('utf8', 'replace')


def line(n):
    return n.start_point[0] + 1


# ---------------------------------------------------------------------------------------------
# Type strings: we keep a tiny form, 'Name' or '[Name]' (array) or None (unknown / not an app type).

def norm_type(s):
    """'HouseModel.Room?' -> 'HouseModel.Room'; '[Room]?' -> '[Room]'; '[String: Room]' -> '[Room]'."""
    if s is None:
        return None
    s = s.strip()
    opt = False
    while s.endswith('?') or s.endswith('!'):
        opt = opt or s.endswith('?')
        s = s[:-1].strip()
    if opt:
        r = norm_type(s)
        return r + '?' if r and not r.endswith('?') else r
    if s.startswith('(') and s.endswith(')') and '->' not in s and ',' not in s:
        return norm_type(s[1:-1])
    m = re.fullmatch(r'Optional<(.+)>', s)
    if m:
        r = norm_type(m.group(1))
        return r + '?' if r and not r.endswith('?') else r
    m = re.fullmatch(r'(?:Array|ArraySlice|Set)<(.+)>', s)
    if m:
        inner = norm_type(m.group(1))
        return '[' + inner + ']' if inner and not inner.startswith('[') else None
    if s.startswith('[') and s.endswith(']'):
        body = s[1:-1]
        depth = 0
        for i, ch in enumerate(body):
            if ch in '[(<':
                depth += 1
            elif ch in '])>':
                depth -= 1
            elif ch == ':' and depth == 0:
                inner = norm_type(body[i + 1:])
                return '[' + inner + ']' if inner and not inner.startswith('[') else None
        inner = norm_type(body)
        return '[' + inner + ']' if inner and not inner.startswith('[') else None
    if '->' in s or s.startswith('(') or ' ' in s.replace(' .', '.'):
        return None
    s = re.sub(r'<.*>$', '', s)
    if not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_.]*', s):
        return None
    return s


def unopt(t):
    return t[:-1] if t and t.endswith('?') else t


def elem_type(t):
    if t and t.startswith('[') and t.endswith(']'):
        return t[1:-1]
    return None


# ---------------------------------------------------------------------------------------------
class Param:
    __slots__ = ('label', 'default', 'func', 'variadic', 'type')

    def __init__(self, label, default, func, variadic, type_=None):
        self.label, self.default, self.func, self.variadic, self.type = label, default, func, variadic, type_

    def __repr__(self):
        return (self.label or '_') + (':' if True else '') + ('=' if self.default else '') + ('...' if self.variadic else '')


class Member:
    def __init__(self, kind, name, static, params, file, ln, type_=None, func_typed=False, owner=None):
        self.kind, self.name, self.static, self.params = kind, name, static, params
        self.file, self.line, self.type, self.func_typed, self.owner = file, ln, type_, func_typed, owner

    def sig(self):
        if self.params is None:
            return f'{self.kind} {self.name}'
        return f'{self.name}(' + ''.join(f'{p.label or "_"}:' + ('=' if p.default else '') for p in self.params) + ')'


class TypeInfo:
    def __init__(self, qual, kind, file, ln):
        self.qual, self.kind, self.file, self.line = qual, kind, file, ln
        self.inherits = []
        self.members = defaultdict(list)       # name -> [Member]
        self.stored = []                       # memberwise params, in order
        self.body_init = False                 # an init in the primary declaration
        self.memberwise_ok = True
        self.generic = False


class Index:
    def __init__(self):
        self.types = {}                        # qual -> TypeInfo
        self.by_simple = defaultdict(set)      # simple name -> {qual}
        self.ext = defaultdict(list)           # extended name text -> [(Member)]
        self.ext_inherits = defaultdict(list)
        self.globals = defaultdict(list)       # top-level funcs/lets
        self.all_member_names = defaultdict(list)  # name -> [Member] (anywhere)

    # ---- declarations
    def add_file(self, path, rel, src, tree):
        self._walk_decls(tree.root_node, src, rel, None)

    def _decl_kind(self, n, src):
        for c in n.children:
            if not c.is_named and c.type in ('struct', 'class', 'enum', 'extension', 'actor'):
                return c.type
        return None

    def _walk_decls(self, node, src, rel, owner):
        for c in node.children:
            if c.type == 'class_declaration':
                self._type_decl(c, src, rel, owner)
            elif c.type == 'protocol_declaration':
                self._protocol_decl(c, src, rel, owner)
            elif owner is None and c.type in ('function_declaration', 'property_declaration'):
                for m in self._members_of(c, src, rel, None):
                    self.globals[m.name].append(m)
            elif c.type in ('if_directive', 'else_directive', 'elseif_directive', 'directive'):
                pass
            elif c.type not in ('class_body', 'enum_class_body') and c.child_count and owner is None:
                # #if blocks at top level: tree-sitter keeps their content as siblings
                pass

    def _type_decl(self, n, src, rel, owner):
        kind = self._decl_kind(n, src)
        name_node = n.child_by_field_name('name')
        if name_node is None:
            return
        name = re.sub(r'<.*', '', txt(src, name_node)).strip()
        body = n.child_by_field_name('body')
        inherits = [re.sub(r'<.*', '', txt(src, c)).strip() for c in n.children if c.type == 'inheritance_specifier']
        if kind == 'extension':
            target = name
            members = self._members_in_body(body, src, rel, target) if body else []
            for m in members:
                self.ext[target].append(m)
                self.all_member_names[m.name].append(m)
            self.ext_inherits[target].extend(inherits)
            if body:
                self._walk_decls(body, src, rel, target)
            return
        qual = f'{owner}.{name}' if owner else name
        ti = self.types.get(qual)
        if ti is None:
            ti = TypeInfo(qual, kind, rel, line(n))
            self.types[qual] = ti
            self.by_simple[name].add(qual)
        ti.inherits.extend(inherits)
        ti.generic = any(c.type == 'type_parameters' for c in n.children)
        if body:
            for m in self._members_in_body(body, src, rel, qual, ti):
                ti.members[m.name].append(m)
                self.all_member_names[m.name].append(m)
            self._walk_decls(body, src, rel, qual)

    def _protocol_decl(self, n, src, rel, owner):
        name = txt(src, n.child_by_field_name('name'))
        qual = f'{owner}.{name}' if owner else name
        ti = TypeInfo(qual, 'protocol', rel, line(n))
        ti.inherits = [re.sub(r'<.*', '', txt(src, c)).strip() for c in n.children if c.type == 'inheritance_specifier']
        self.types[qual] = ti
        self.by_simple[name].add(qual)
        body = n.child_by_field_name('body')
        if body:
            for c in body.children:
                if c.type in ('protocol_function_declaration', 'protocol_property_declaration', 'init_declaration'):
                    for m in self._members_of(c, src, rel, qual):
                        ti.members[m.name].append(m)
                        self.all_member_names[m.name].append(m)

    def _members_in_body(self, body, src, rel, owner, ti=None):
        out = []
        for c in body.children:
            out.extend(self._members_of(c, src, rel, owner, ti))
        return out

    @staticmethod
    def _modifiers(n, src):
        mods = [c for c in n.children if c.type == 'modifiers']
        return txt(src, mods[0]) if mods else ''

    def params_of(self, n, src):
        ps = []
        kids = n.children
        for i, c in enumerate(kids):
            if c.type == 'parameter':
                ext = c.child_by_field_name('external_name')
                nm = c.child_by_field_name('name')
                label = txt(src, ext) if ext is not None else (txt(src, nm) if nm is not None else None)
                if label == '_':
                    label = None
                t = None
                for cc in c.children:
                    if cc.type in TYPE_NODES:
                        t = cc
                ttxt = txt(src, t) if t is not None else ''
                variadic = any((not cc.is_named and cc.type == '...') for cc in c.children) or ttxt.endswith('...')
                func = (t is not None and t.type == 'function_type') or '->' in ttxt or '@escaping' in txt(src, c)
                if t is not None and t.type == 'user_type' and re.fullmatch(r'[A-Z]\w*', ttxt) and len(ttxt) <= 2:
                    func = None   # a generic parameter: could be a closure
                default = i + 1 < len(kids) and n.field_name_for_child(i + 1) == 'default_value' if False else False
                # default value: '=' then an expression right after the parameter
                j = i + 1
                if j < len(kids) and not kids[j].is_named and kids[j].type == '=':
                    default = True
                elif j < len(kids) and n.field_name_for_child(j) == 'default_value':
                    default = True
                ps.append(Param(label, default, func, variadic, norm_type(ttxt.rstrip('.'))))
        return ps

    def ret_type(self, n, src):
        seen_arrow = False
        for c in n.children:
            if not c.is_named and c.type == '->':
                seen_arrow = True
            elif seen_arrow and c.type in TYPE_NODES:
                return txt(src, c)
        return None

    def _members_of(self, c, src, rel, owner, ti=None):
        out = []
        mods = self._modifiers(c, src)
        static = bool(re.search(r'\b(static|class)\b', mods))
        if c.type in ('function_declaration', 'protocol_function_declaration'):
            nm = c.child_by_field_name('name')
            if nm is None:
                return out
            name = txt(src, nm)
            out.append(Member('func', name, static, self.params_of(c, src), rel, line(c), self.ret_type(c, src), owner=owner))
        elif c.type == 'init_declaration':
            ps = self.params_of(c, src)
            out.append(Member('init', 'init', True, ps, rel, line(c), owner=owner))
            if ti is not None:
                ti.body_init = True
        elif c.type == 'subscript_declaration':
            out.append(Member('subscript', 'subscript', static, self.params_of(c, src), rel, line(c), self.ret_type(c, src), owner=owner))
        elif c.type in ('property_declaration', 'protocol_property_declaration'):
            is_let = any(cc.type == 'value_binding_pattern' and txt(src, cc).startswith('let') for cc in c.children)
            computed = any(cc.type in ('computed_property', 'protocol_property_requirements') for cc in c.children)
            lazy = 'lazy' in mods
            attrs = re.findall(r'@(\w+)', mods)
            wrapper = [a for a in attrs if a not in NON_WRAPPER_ATTRS]
            # one declaration can bind several names: `var a, b: Double`, `let x = 1, y = 2`
            kids = c.children
            groups = []
            for i, cc in enumerate(kids):
                if cc.type == 'pattern' and c.field_name_for_child(i) == 'name':
                    groups.append({'name': txt(src, cc), 'type': None, 'value': None, 'node': cc})
                elif cc.type == 'type_annotation' and groups:
                    groups[-1]['type'] = cc
                elif groups and c.field_name_for_child(i) == 'value':
                    groups[-1]['value'] = cc
            # a type annotation applies backwards to earlier names without one (var a, b: Double)
            last_t = None
            for g in reversed(groups):
                if g['type'] is not None:
                    last_t = g['type']
                elif g['value'] is None:
                    g['type'] = last_t
            for g in groups:
                if not re.fullmatch(r'\w+', g['name']):
                    continue
                tnode = g['type']
                ttxt = None
                if tnode is not None:
                    tt = [x for x in tnode.children if x.type in TYPE_NODES]
                    ttxt = txt(src, tt[0]) if tt else txt(src, tnode).lstrip(':').strip()
                func_typed = bool(ttxt and ('->' in ttxt))
                m = Member('prop', g['name'], static, None, rel, line(c), ttxt, func_typed, owner=owner)
                m.value = g['value']
                m.src = src
                out.append(m)
                if ti is not None and not static and not computed and ti.kind == 'struct':
                    has_val = g['value'] is not None
                    opt = bool(ttxt and ttxt.strip().endswith('?')) and not is_let
                    if wrapper:
                        w = wrapper[0]
                        wattr = re.search(r'@' + w + r'\s*\(', mods)
                        default = has_val or bool(wattr) or w in DEFAULT_WRAPPERS or opt
                        ti.stored.append(Param(g['name'], default, func_typed, False, norm_type(ttxt)))
                    elif is_let and has_val:
                        pass
                    else:
                        default = has_val or opt or lazy
                        ti.stored.append(Param(g['name'], default, func_typed, False, norm_type(ttxt)))
                    if re.search(r'\b(private|fileprivate)\b(?!\s*\(set\))', mods) and not has_val and not wrapper:
                        ti.memberwise_private = rel
        elif c.type == 'enum_entry':
            names = [cc for cc in c.children if cc.type == 'simple_identifier' and c.field_name_for_child(c.children.index(cc)) == 'name']
            # enum_entry: name [data_contents] [raw_value], possibly several (case a, b(Int))
            kids = c.children
            for i, cc in enumerate(kids):
                if cc.type == 'simple_identifier' and c.field_name_for_child(i) == 'name':
                    ps = None
                    if i + 1 < len(kids) and kids[i + 1].type == 'enum_type_parameters':
                        ps = self._enum_params(kids[i + 1], src)
                    out.append(Member('case', txt(src, cc), True, ps, rel, line(c), owner, owner=owner))
        elif c.type == 'class_declaration' or c.type == 'protocol_declaration':
            nm = c.child_by_field_name('name')
            if nm is not None and self._decl_kind(c, src) != 'extension':
                out.append(Member('type', re.sub(r'<.*', '', txt(src, nm)), True, None, rel, line(c), owner=owner))
        elif c.type == 'typealias_declaration':
            nm = c.child_by_field_name('name')
            if nm is not None:
                out.append(Member('type', txt(src, nm), True, None, rel, line(c), owner=owner))
        return out

    def _enum_params(self, n, src):
        ps = []
        pending_label = None
        for cc in n.children:
            if cc.type == 'simple_identifier':
                pending_label = txt(src, cc)
            elif cc.type in TYPE_NODES:
                ps.append(Param(pending_label, False, cc.type == 'function_type', False, norm_type(txt(src, cc))))
                pending_label = None
            elif not cc.is_named and cc.type == '=':
                if ps:
                    ps[-1].default = True
        return ps

    # ---- lookups
    def resolve_type_name(self, name, ctx_owner=None):
        """A type name as written ('Room', 'HouseModel.Room') -> qual, or None if not an app type / ambiguous."""
        if name is None:
            return None
        if name in self.types:
            # a nested type shadows a top-level one inside its owner
            if ctx_owner and '.' not in name:
                parts = ctx_owner.split('.')
                for k in range(len(parts), 0, -1):
                    q = '.'.join(parts[:k]) + '.' + name
                    if q in self.types:
                        return q
            return name
        if '.' in name:
            head, rest = name.split('.', 1)
            hq = self.resolve_type_name(head, ctx_owner)
            if hq and f'{hq}.{rest}' in self.types:
                return f'{hq}.{rest}'
            return None
        if ctx_owner:
            parts = ctx_owner.split('.')
            for k in range(len(parts), 0, -1):
                q = '.'.join(parts[:k]) + '.' + name
                if q in self.types:
                    return q
        cands = self.by_simple.get(name, set())
        if len(cands) == 1:
            return next(iter(cands))
        return None

    def ext_keys(self, qual):
        simple = qual.split('.')[-1]
        keys = [qual]
        if simple != qual and self.resolve_type_name(simple) == qual:
            keys.append(simple)
        return keys

    def inherits_of(self, qual):
        ti = self.types.get(qual)
        out = list(ti.inherits) if ti else []
        for k in self.ext_keys(qual):
            out.extend(self.ext_inherits.get(k, []))
        return out

    def closed(self, qual, _seen=None):
        """True when every member of the type is known (no framework protocol/superclass adds any)."""
        _seen = _seen or set()
        if qual in _seen:
            return True
        _seen.add(qual)
        ti = self.types.get(qual)
        if ti is None:
            return False
        for inh in self.inherits_of(qual):
            inh = inh.strip()
            if inh in KNOWN_PROTOS or inh in RAW_TYPES:
                continue
            q = self.resolve_type_name(inh, qual)
            if q and self.types[q].kind == 'protocol':
                if not self.closed(q, _seen):
                    return False
                continue
            if q and self.types[q].kind == 'class':
                if not self.closed(q, _seen):
                    return False
                continue
            return False
        return True

    def members(self, qual, name, _seen=None):
        """Every declaration of `name` on the type: body, extensions, app protocols, superclasses."""
        _seen = _seen or set()
        if qual in _seen:
            return []
        _seen.add(qual)
        out = []
        ti = self.types.get(qual)
        if ti:
            out.extend(ti.members.get(name, []))
        for k in self.ext_keys(qual):
            out.extend(m for m in self.ext.get(k, []) if m.name == name)
        for inh in self.inherits_of(qual):
            q = self.resolve_type_name(inh.strip(), qual)
            if q:
                out.extend(self.members(q, name, _seen))
            # app extensions on framework protocols (extension View { func alarmInset })
            out.extend(m for m in self.ext.get(inh.strip(), []) if m.name == name)
        return out

    def synthesized(self, qual, name):
        ti = self.types.get(qual)
        if ti is None:
            return False
        for inh in self.inherits_of(qual):
            if name in KNOWN_PROTOS.get(inh.strip(), []):
                return True
        if ti.kind == 'enum' and name == 'rawValue' and any(i.strip() in RAW_TYPES for i in self.inherits_of(qual)):
            return True
        if name in ('self', 'Type', 'init'):
            return True
        return False

    def init_overloads(self, qual):
        """List of param lists, or None when the lint cannot know every initialiser."""
        ti = self.types.get(qual)
        if ti is None or ti.kind == 'protocol':
            return None
        if not self.closed(qual):
            # framework protocols can add inits (Decodable is the only one we model)
            pass
        ovs = [m.params for m in self.members(qual, 'init') if m.kind == 'init']
        inh = [i.strip() for i in self.inherits_of(qual)]
        if ti.kind == 'struct':
            if not ti.body_init:
                ovs.append(ti.stored)
        elif ti.kind == 'class':
            sup = [i for i in inh if i not in KNOWN_PROTOS and not (self.resolve_type_name(i, qual) and self.types[self.resolve_type_name(i, qual)].kind == 'protocol')]
            if sup:
                return None            # inherited initialisers from a superclass we don't model
            if not ti.body_init:
                ovs.append([])
        elif ti.kind == 'enum':
            if any(i in RAW_TYPES for i in inh):
                ovs.append([Param('rawValue', False, False, False)])
        if any(i in ('Codable', 'Decodable') for i in inh):
            ovs.append([Param('from', False, False, False)])
        # protocols outside our list could require inits we don't see (e.g. ExpressibleByStringLiteral)
        for i in inh:
            if i.startswith('ExpressibleBy'):
                return None
        return ovs


# ---------------------------------------------------------------------------------------------
# Argument / parameter matching (Swift's labelled-argument rules, simplified).

def match(params, args, trailing):
    """args: [label|None]; trailing: [label|None] (first one unlabelled). True if some match exists."""
    i = 0
    n = len(params)
    k = 0
    while k < len(args):
        a = args[k]
        while True:
            if i >= n:
                return False
            p = params[i]
            if p.label == a:
                i += 1
                k += 1
                if p.variadic:
                    while k < len(args) and args[k] is None:
                        k += 1
                break
            if p.default or p.variadic:
                i += 1
                continue
            return False
    for t_idx, t in enumerate(trailing):
        while True:
            if i >= n:
                return False
            p = params[i]
            if t is None and t_idx == 0:
                if p.func is not False:
                    # forward scan: skip a defaulted closure param if a later param still needs a closure
                    if p.default and any((q.func is not False) and not q.default for q in params[i + 1:]):
                        i += 1
                        continue
                    i += 1
                    break
                if p.default or p.variadic:
                    i += 1
                    continue
                return False
            else:
                if p.label == t:
                    i += 1
                    break
                if p.default or p.variadic:
                    i += 1
                    continue
                return False
    while i < n:
        if not (params[i].default or params[i].variadic):
            return False
        i += 1
    return True


def unprefix(callee):
    """tree-sitter parses `!T.f(x)` as a call whose callee is `!T.f`: look through the prefix operator."""
    while callee.type == 'prefix_expression' and callee.children and callee.children[0].type != '.':
        tg = callee.child_by_field_name('target')
        if tg is None:
            break
        callee = tg
    return callee


def call_args(src, call):
    """call_expression -> (callee node, [labels], [trailing labels]) ; None if not a plain call."""
    suf = [c for c in call.children if c.type == 'call_suffix']
    if not suf:
        return None
    suf = suf[0]
    for c in suf.children:
        if c.type == 'value_arguments':
            for a in c.children:
                if a.type == 'value_argument' and not [x for x in a.children if x.is_named and x.type != 'value_argument_label']:
                    return None      # `f(_:)` / `f(a:b:)`: a function reference, not a call
    args, trailing = [], []
    pending = None
    for c in suf.children:
        if c.type == 'value_arguments':
            for a in c.children:
                if a.type == 'value_argument':
                    lab = [x for x in a.children if x.type == 'value_argument_label']
                    if lab:
                        lt = txt(src, lab[0]).strip()
                        # `f(x:)` function-reference style: no value -> not a call
                        args.append(lt)
                    else:
                        args.append(None)
        elif c.type in ('lambda_literal', 'annotated_lambda'):
            trailing.append(pending)
            pending = None
        elif c.type == 'simple_identifier':
            pending = txt(src, c)
    p = call.parent
    while p is not None and p.type in ('await_expression', 'try_expression'):
        if p.parent is not None and p.parent.type == 'call_expression' and p.parent.children[0] == p:
            outer = [c for c in p.parent.children if c.type == 'call_suffix']
            if outer and not [c for c in outer[0].children if c.type == 'value_arguments']:
                pend = None
                for c in outer[0].children:
                    if c.type in ('lambda_literal', 'annotated_lambda'):
                        trailing.append(pend)
                        pend = None
                    elif c.type == 'simple_identifier':
                        pend = txt(src, c)
            break
        p = p.parent
    return call.children[0], args, trailing


# ---------------------------------------------------------------------------------------------
class FileLint:
    SCOPE_NODES = {'function_declaration', 'init_declaration', 'computed_property', 'lambda_literal',
                   'property_declaration', 'subscript_declaration', 'computed_getter', 'computed_setter',
                   'willset_didset_block', 'deinit_declaration'}

    def __init__(self, idx, rel, src, tree, findings, unjudged):
        self.idx, self.rel, self.src, self.tree = idx, rel, src, tree
        self.F, self.U = findings, unjudged
        self.lines = src.decode('utf8', 'replace').split('\n')
        self._bind_cache = {}
        self._depth = 0

    def add(self, n, kind, msg, decl=None, fix=None, conf='sure'):
        self.F.append(dict(file=self.rel, line=line(n), kind=kind, msg=msg, decl=decl, fix=fix, conf=conf,
                           code=self.lines[line(n) - 1].strip()[:140]))

    # ---- scope helpers
    def owner_of(self, n):
        """Qualified name of the innermost enclosing app type (or extension target)."""
        names = []
        p = n.parent
        while p is not None:
            if p.type == 'class_declaration':
                nm = p.child_by_field_name('name')
                if nm is not None:
                    names.append(re.sub(r'<.*', '', txt(self.src, nm)).strip())
            p = p.parent
        if not names:
            return None
        names.reverse()
        q = '.'.join(names)
        r = self.idx.resolve_type_name(q) or self.idx.resolve_type_name(names[-1])
        return r

    def member_root(self, n):
        """The outermost declaration inside a type body (or top-level declaration) containing n."""
        p, last = n, n
        while p.parent is not None and p.parent.type not in ('class_body', 'enum_class_body', 'source_file', 'protocol_body'):
            p = p.parent
        return p

    def bindings(self, root):
        """name -> set of type strings (None = unknown) for every name bound inside root."""
        key = (root.start_byte, root.end_byte)
        if key in self._bind_cache:
            return self._bind_cache[key]
        b = defaultdict(set)
        self._bind_cache[key] = b
        src = self.src
        owner = self.owner_of(root)
        stack = [root]
        while stack:
            n = stack.pop()
            t = n.type
            if t == 'parameter' and n is not root:
                nm = n.child_by_field_name('name')
                if nm is not None:
                    tt = [c for c in n.children if c.type in TYPE_NODES]
                    b[txt(src, nm)].add(norm_type(txt(src, tt[0])) if tt else None)
            elif t == 'function_declaration' and n is not root:
                nm = n.child_by_field_name('name')
                if nm is not None:
                    b[txt(src, nm)].add(None)
            elif t == 'lambda_parameter':
                nm = [c for c in n.children if c.type == 'simple_identifier']
                tt = [c for c in n.children if c.type in TYPE_NODES]
                for c in nm[-1:]:
                    b[txt(src, c)].add(norm_type(txt(src, tt[0])) if tt else None)
            elif t == 'lambda_function_type_parameters' or t == 'lambda_function_type':
                for c in n.children:
                    if c.type == 'simple_identifier':
                        b[txt(src, c)].add(None)
            elif t == 'property_declaration' and n is not root:
                kids = n.children
                for i, c in enumerate(kids):
                    if c.type == 'pattern' and n.field_name_for_child(i) == 'name':
                        names = [x for x in self._pattern_names(c)]
                        tt = None
                        val = None
                        for j in range(i + 1, len(kids)):
                            if kids[j].type == 'type_annotation':
                                tt = kids[j]
                            elif n.field_name_for_child(j) == 'value':
                                val = kids[j]
                                break
                            elif kids[j].type == 'pattern':
                                break
                        if len(names) == 1 and txt(src, c).strip() == names[0]:
                            if tt is not None:
                                ty = [x for x in tt.children if x.type in TYPE_NODES]
                                b[names[0]].add(norm_type(txt(src, ty[0])) if ty else None)
                            elif val is not None:
                                b[names[0]].add(('infer', val))
                            else:
                                b[names[0]].add(None)
                        else:
                            for nm in names:
                                b[nm].add(None)
            elif t in ('if_statement', 'guard_statement', 'while_statement', 'repeat_while_statement'):
                self._cond_bindings(n, b)
            elif t == 'for_statement':
                kids = n.children
                pat = [c for c in kids if c.type == 'pattern']
                coll = n.child_by_field_name('collection')
                if pat:
                    names = self._pattern_names(pat[0])
                    if len(names) == 1 and txt(src, pat[0]).strip() == names[0] and coll is not None:
                        b[names[0]].add(('elem', coll))
                    else:
                        for nm in names:
                            b[nm].add(None)
            elif t in ('switch_pattern', 'catch_block', 'pattern') and n.parent is not None and n.parent.type in ('switch_entry', 'catch_block', 'switch_pattern'):
                for nm in self._pattern_names(n):
                    b[nm].add(None)
                if t == 'catch_block':
                    b['error'].add(None)
            elif t == 'catch_block':
                b['error'].add(None)
                for c in n.children:
                    if c.type == 'pattern':
                        for nm in self._pattern_names(c):
                            b[nm].add(None)
            elif t == 'simple_identifier' and n.parent is not None and n.parent.type in ('pattern', 'value_binding_pattern', 'switch_pattern') and n.parent.parent is not None and n.parent.parent.type not in ('property_declaration',):
                b[txt(src, n)].add(None)
            for c in n.children:
                stack.append(c)
        return b

    def _pattern_names(self, n):
        out = []
        st = [n]
        while st:
            x = st.pop()
            if x.type == 'simple_identifier':
                out.append(txt(self.src, x))
            elif x.type in ('user_type', 'type_annotation', 'navigation_suffix'):
                continue
            st.extend(x.children)
        return out

    def _cond_bindings(self, n, b):
        src = self.src
        kids = n.children
        for i, c in enumerate(kids):
            if c.type == 'value_binding_pattern' or (not c.is_named and c.type in ('let', 'var')):
                # if let NAME [: T] = EXPR   /   if let NAME
                j = i + 1
                if j < len(kids) and kids[j].type in ('simple_identifier', 'pattern'):
                    pn = kids[j]
                    names = self._pattern_names(pn) if pn.type == 'pattern' else [txt(src, pn)]
                    simple = len(names) == 1 and txt(src, pn).strip() == names[0]
                    tt, val = None, None
                    k = j + 1
                    while k < len(kids):
                        if kids[k].type == 'type_annotation':
                            tt = kids[k]
                        elif not kids[k].is_named and kids[k].type == '=':
                            val = kids[k + 1] if k + 1 < len(kids) else None
                            break
                        elif not kids[k].is_named and kids[k].type in (',', '{', 'else'):
                            break
                        k += 1
                    if simple:
                        if tt is not None:
                            ty = [x for x in tt.children if x.type in TYPE_NODES]
                            b[names[0]].add(norm_type(txt(src, ty[0])) if ty else None)
                        elif val is not None:
                            b[names[0]].add(('unwrap', val))
                        else:
                            b[names[0]].add(('shorthand', pn))
                    else:
                        for nm in names:
                            b[nm].add(None)

    def resolve_binding(self, types, use_node):
        out = set()
        for t in types:
            if isinstance(t, tuple):
                if t[0] == 'infer':
                    out.add(self.type_of(t[1]))
                elif t[0] == 'unwrap':
                    out.add(unopt(self.type_of(t[1])))
                elif t[0] == 'shorthand':
                    o = self.owner_of(use_node)
                    nm = txt(self.src, t[1]).strip()
                    ms = self.idx.members(o, nm) if o else []
                    r = self.member_value(ms, o) if ms else None
                    out.add(unopt(r[1]) if r else None)
                elif t[0] == 'elem':
                    out.add(elem_type(self.type_of(t[1])))
                else:
                    out.add(None)
            else:
                out.add(t)
        if len(out) == 1:
            return next(iter(out))
        return None

    def ident_type(self, name, n):
        """Type of a bare identifier at node n: ('val', T) / ('type', qual) / None."""
        if self._depth > 25:
            return None
        self._depth += 1
        try:
            root = self.member_root(n)
            # walk scopes outward: every enclosing member root (nested types too)
            r = root
            b = self.bindings(r)
            if name in b:
                t = self.resolve_binding(b[name], n)
                if t is None:
                    return None
                q = self.qual_of_value_type(t, n)
                return ('val', q) if q else None
            owner = self.owner_of(n)
            o = owner
            while o:
                ms = self.idx.members(o, name)
                if ms:
                    return self.member_value(ms, o)
                if not self.idx.closed(o) and not self.idx.types.get(o):
                    return None
                o = o.rsplit('.', 1)[0] if '.' in o else None
            if name in self.idx.globals:
                gs = self.idx.globals[name]
                return self.member_value(gs, None)
            q = self.idx.resolve_type_name(name, owner)
            if q:
                return ('type', q)
            return None
        finally:
            self._depth -= 1

    def rv(self, t, ctx):
        """Resolve a normalised type string ('Room', 'Room?', '[Room]', '[Room]?') against app types."""
        if t is None:
            return None
        opt = t.endswith('?')
        base = t[:-1] if opt else t
        if base.startswith('['):
            e = elem_type(base)
            if e is None:
                return None
            r = self.rv(e, ctx)
            out = '[' + r + ']' if r else None
        elif base == 'Self':
            out = ctx
        else:
            out = self.idx.resolve_type_name(base, ctx)
            if out and self.idx.types[out].kind == 'protocol':
                return None
        if out is None:
            return None
        return out + '?' if opt else out

    def qual_of_value_type(self, t, n):
        return self.rv(t, self.owner_of(n))

    def member_value(self, ms, owner):
        """Members found for a name -> ('val', type) for a property with an app type, else None."""
        props = [m for m in ms if m.kind == 'prop']
        cases = [m for m in ms if m.kind == 'case']
        if cases and len(cases) == len(ms):
            return ('val', cases[0].owner) if cases[0].params is None else None
        if len(props) != 1 or len(ms) != 1:
            return None
        m = props[0]
        t = norm_type(m.type) if m.type else None
        if t is None and getattr(m, 'value', None) is not None and m.owner is not None:
            # `var x = Foo()` / `static let shared = Foo()` with no annotation: infer from a constructor call
            v = m.value
            if v.type == 'call_expression' and v.children[0].type == 'simple_identifier':
                cname = txt(m.src, v.children[0])
                q = self.idx.resolve_type_name(cname, m.owner)
                if q and self.idx.types[q].kind != 'protocol':
                    return ('val', q)
            return None
        r = self.rv(t, m.owner)
        return ('val', r) if r else None

    def func_value(self, ms, owner):
        fs = [m for m in ms if m.kind in ('func', 'subscript')]
        rts = {norm_type(m.type) if m.type else None for m in fs}
        if len(rts) != 1 or len(fs) != len(ms):
            return None
        r = self.rv(next(iter(rts)), fs[0].owner)
        return ('val', r) if r else None

    def chain(self, r, tgt, nav):
        """x?.member is optional even when member is not."""
        if r is None or r[0] != 'val':
            return r
        suf = nav.child_by_field_name('suffix')
        between = self.src[tgt.end_byte:suf.start_byte].decode() if suf is not None else ''
        if '?' in between and not r[1].endswith('?'):
            return ('val', r[1] + '?')
        return r

    def base_of(self, tgt, nav):
        """Type of the target of a member access `tgt.name` / `tgt?.name`, unwrapped when the access
        unwraps it. Returns ('type'|'val', qual) or None (unknown, Optional's own members, arrays)."""
        src = self.src
        if tgt.type == 'user_type':
            q = self.idx.resolve_type_name(re.sub(r'<.*', '', txt(src, tgt)), self.owner_of(nav))
            return ('type', q) if q else None
        base = self.type_of2(tgt)
        if base is None or base[1] is None:
            return None
        kind, q = base
        between = src[tgt.end_byte:nav.child_by_field_name('suffix').start_byte].decode() if nav.child_by_field_name('suffix') is not None else ''
        if q.endswith('?'):
            if '?' in between:
                q = q[:-1]
            else:
                return None          # members of Optional itself (map, flatMap, ...)
        if q.startswith('['):
            return None
        return (kind, q)

    def type_of(self, n):
        """App type (qual or [qual]) of an expression's value, or None."""
        r = self.type_of2(n)
        if r and r[0] == 'val':
            return r[1]
        return None

    def type_of2(self, n):
        if n is None or self._depth > 25:
            return None
        self._depth += 1
        try:
            t = n.type
            src = self.src
            if t in ('self_expression',) or (t == 'simple_identifier' and txt(src, n) == 'self'):
                o = self.owner_of(n)
                return ('val', o) if o else None
            if t == 'simple_identifier':
                return self.ident_type(txt(src, n), n)
            if t == 'postfix_expression' or t == 'parenthesized_expression' or t == 'try_expression' or t == 'await_expression' or t == 'force_unwrap_expression':
                named = [c for c in n.children if c.is_named]
                if t == 'postfix_expression' and named:
                    r = self.type_of2(named[0])
                    if r and any(c.type == 'bang' for c in n.children):
                        return (r[0], unopt(r[1]))
                    return r
                return self.type_of2(named[-1]) if named else None
            if t == 'navigation_expression':
                tgt = n.child_by_field_name('target')
                suf = n.child_by_field_name('suffix')
                if suf is None or tgt is None:
                    return None
                sname = [c for c in suf.children if c.type == 'simple_identifier']
                if not sname:
                    return None
                name = txt(src, sname[0])
                base = self.base_of(tgt, n)
                if base is None:
                    return None
                kind, q = base
                ms = self.idx.members(q, name)
                if not ms:
                    nested = f'{q}.{name}'
                    if kind == 'type' and nested in self.idx.types:
                        return ('type', nested)
                    return None
                r = self.member_value(ms, q)
                return self.chain(r, tgt, n)
            if t == 'call_expression':
                callee = unprefix(n.children[0])
                if callee.type == 'simple_identifier':
                    name = txt(src, callee)
                    it = self.ident_type(name, callee)
                    if it and it[0] == 'type':
                        return ('val', it[1])
                    o = self.owner_of(n)
                    if o:
                        ms = self.idx.members(o, name)
                        if ms:
                            return self.func_value(ms, o)
                    return None
                if callee.type == 'navigation_expression':
                    tgt = callee.child_by_field_name('target')
                    suf = callee.child_by_field_name('suffix')
                    sname = [c for c in suf.children if c.type == 'simple_identifier'] if suf is not None else []
                    if not sname or tgt is None:
                        return None
                    name = txt(src, sname[0])
                    base = self.base_of(tgt, callee)
                    if not base:
                        return None
                    if name == 'init' and base[0] == 'type':
                        return ('val', base[1])
                    ms = self.idx.members(base[1], name)
                    if ms and all(m.kind == 'case' for m in ms):
                        return ('val', base[1])
                    return self.chain(self.func_value(ms, base[1]) if ms else None, tgt, callee)
                if callee.type == 'user_type':
                    q = self.idx.resolve_type_name(re.sub(r'<.*', '', txt(src, callee)), self.owner_of(n))
                    return ('val', q) if q else None
                return None
            if t == 'call_expression' or t == 'subscript_expression':
                return None
            return None
        finally:
            self._depth -= 1

    # ---- checks
    def run(self):
        st = [self.tree.root_node]
        while st:
            n = st.pop()
            if n.type == 'ERROR' or n.is_missing:
                self.add(n, 'parse', 'syntax error (tree-sitter could not parse this)', fix='check braces/parentheses')
            if n.type == 'call_expression':
                try:
                    self.check_call(n)
                except RecursionError:
                    pass
            elif n.type == 'navigation_expression' and not (n.parent is not None and n.parent.type == 'call_expression' and n.parent.children[0] == n):
                self.check_nav(n)
            elif n.type == 'simple_identifier':
                self.check_ident(n)
            st.extend(n.children)
        self.text_checks()

    def check_ident(self, n):
        """A bare lowercase name in an expression must be declared somewhere it can be seen."""
        p = n.parent
        if p is None or p.type in IDENT_SKIP_PARENTS:
            return
        fld = p.field_name_for_child(p.children.index(n))
        if fld in ('name', 'suffix', 'external_name', 'bound_identifier', 'reference_specifier', 'label') and p.type not in ('value_argument',):
            return
        if p.type == 'value_argument' and fld == 'name':
            return
        if p.type == 'prefix_expression' and p.children[0].type == '.':
            return               # implicit member `.leading`
        k = n.start_byte - 1
        while k >= 0 and self.src[k:k + 1] in (b' ', b'\t', b'\n'):
            k -= 1
        if k >= 0 and self.src[k:k + 1] == b'.':
            return               # `.dateTime.hour()`: an implicit member chain
        name = txt(self.src, n)
        if not name[:1].islower() or name in FRAMEWORK_GLOBALS or name.startswith('$'):
            return
        # inside an attribute (@Environment(\.x)), a key path, a #selector / #available / directive: skip
        q = p
        while q is not None and q.type not in ('class_body', 'source_file'):
            if q.type in ('attribute', 'key_path_expression', 'availability_condition', 'directive', 'selector_expression'):
                return
            q = q.parent
        self.U['JUDGED: bare names looked up (locals, members, globals)'] += 1
        root = self.member_root(n)
        if name in self.bindings(root):
            return
        o = self.owner_of(n)
        chain = []
        x = o
        while x:
            chain.append(x)
            x = x.rsplit('.', 1)[0] if '.' in x else None
        for x in chain:
            if self.idx.members(x, name) or self.idx.synthesized(x, name):
                return
        if name in self.idx.globals:
            return
        # file-level bindings (top-level `let` in an #if block, etc.)
        if name in self.bindings(self.tree.root_node):
            return
        if o is None:
            q = n.parent
            while q is not None and q.type != 'class_declaration':
                q = q.parent
            if q is not None:
                return           # inside an extension of a framework type: its members are unknown
        if any(self.idx.types[x].kind == 'class' and not self.idx.closed(x) for x in chain if x in self.idx.types):
            return               # a framework superclass (UIViewController, NSObject, ...) supplies members
        if o and not all(self.idx.closed(x) for x in chain):
            conf = 'likely'      # View / framework protocol members could supply it
        elif o is None:
            conf = 'likely'
        else:
            conf = 'sure'
        ms = self.idx.all_member_names.get(name, [])
        where = '; elsewhere: ' + ', '.join(sorted({f'{m.owner or "global"} ({m.file}:{m.line})' for m in ms})[:3]) if ms else ''
        self.add(n, 'member', f"'{name}' is not declared in {o or 'this scope'} or any enclosing scope{where}",
                 decl=(f'{self.idx.types[o].file}:{self.idx.types[o].line} ({self.idx.types[o].kind} {o})' if o in self.idx.types else None),
                 conf=conf)

    def labels_msg(self, args, trailing):
        s = '(' + ', '.join((a or '_') + ':' for a in args) + ')'
        if trailing:
            s += ' ' + ' '.join(('{ }' if t is None else f'{t}: {{ }}') for t in trailing)
        return s

    def report_labels(self, n, what, ovs, args, trailing, decls, conf='sure'):
        sigs = '; '.join('(' + ', '.join((p.label or '_') + ':' + (' =' if p.default else '') for p in ps) + ')' for ps in ovs)
        dl = '; '.join(f'{m.file}:{m.line}' for m in decls) if decls else ''
        self.add(n, 'label', f'{what}{self.labels_msg(args, trailing)} matches no declaration: {sigs}', decl=dl, conf=conf)

    def check_call(self, n):
        ca = call_args(self.src, n)
        if ca is None:
            return
        callee, args, trailing = ca
        src = self.src
        owner = self.owner_of(n)
        callee = unprefix(callee)
        if callee.type in ('simple_identifier', 'user_type'):
            name = re.sub(r'<.*', '', txt(src, callee)).strip()
            if name in ('self', 'super'):
                return
            # a local closure / variable shadows everything
            b = self.bindings(self.member_root(n))
            if name in b:
                return
            if name[:1].isupper():
                q = self.idx.resolve_type_name(name, owner)
                if not q:
                    return
                ovs = self.idx.init_overloads(q)
                if ovs is None:
                    self.U['init of a type with a framework superclass/protocol'] += 1
                    return
                self.U['JUDGED: initialiser call of an app type'] += 1
                if not any(match(ps, args, trailing) for ps in ovs):
                    decl = [m for m in self.idx.members(q, 'init') if m.kind == 'init']
                    ti = self.idx.types[q]
                    dl = [f'{ti.file}:{ti.line} ({ti.kind} {q})'] + [f'{m.file}:{m.line}' for m in decl]
                    sigs = '; '.join('init(' + ', '.join((p.label or '_') + ':' + (' =' if p.default else '') for p in ps) + ')' for ps in ovs)
                    self.add(n, 'label', f'{q}{self.labels_msg(args, trailing)} matches no initialiser: {sigs}', decl='; '.join(dl))
                return
            # bare call: a method of the enclosing type, or a global function
            o = owner
            while o:
                ms = self.idx.members(o, name)
                if ms:
                    self.U['JUDGED: bare call of an app method'] += 1
                    self.check_overloads(n, f'{name}', ms, args, trailing)
                    return
                o = o.rsplit('.', 1)[0] if '.' in o else None
            if owner and not self.idx.closed(owner):
                # View / framework protocol members (padding, onAppear, ...) are reachable bare
                if name in self.idx.globals:
                    self.U['bare call in a framework-conforming type that is also a global'] += 1
                return
            if name in self.idx.globals:
                self.check_overloads(n, name, self.idx.globals[name], args, trailing)
            return
        if callee.type == 'navigation_expression':
            tgt = callee.child_by_field_name('target')
            suf = callee.child_by_field_name('suffix')
            sname = [c for c in suf.children if c.type == 'simple_identifier'] if suf is not None else []
            if not sname:
                return
            name = txt(src, sname[0])
            if tgt is None:
                # implicit member: .foo(...)
                if not self.by_name(n, name, args, trailing, implicit=True, at=suf):
                    self.U['implicit member call (.name(...)): contextual type unknown'] += 1
                return
            base = self.base_of(tgt, callee)
            if base is None or base[1] is None:
                if not self.by_name(n, name, args, trailing, implicit=False, at=suf):
                    self.U['method call on a value whose type the lint cannot infer (framework/closure/Optional/array)'] += 1
                return
            self.U['JUDGED: method call on an app type'] += 1
            kind, q = base
            if name == 'init' and kind == 'type':
                ovs = self.idx.init_overloads(q)
                if ovs is not None and not any(match(ps, args, trailing) for ps in ovs):
                    self.add(n, 'label', f'{q}.init{self.labels_msg(args, trailing)} matches no initialiser', decl=f'{self.idx.types[q].file}:{self.idx.types[q].line}')
                return
            ms = self.idx.members(q, name)
            if not ms:
                if self.idx.synthesized(q, name) or f'{q}.{name}' in self.idx.types:
                    return
                if self.idx.closed(q):
                    ti = self.idx.types[q]
                    self.add(callee, 'member', f"{q} has no member '{name}'", decl=f'{ti.file}:{ti.line} ({ti.kind} {q})')
                return
            if kind == 'type':
                ms2 = [m for m in ms if m.static or m.kind in ('case', 'type')]
                if not ms2 and self.idx.closed(q):
                    self.add(callee, 'member', f"{q}.{name} is not a static member (instance only)", decl='; '.join(f'{m.file}:{m.line}' for m in ms))
                    return
                ms = ms2 or ms
            self.check_overloads(suf, f'{q}.{name}', ms, args, trailing)

    def by_name(self, n, name, args, trailing, implicit, at=None):
        """Receiver type unknown (a SwiftUI modifier chain, a closure parameter, ...): if `name` is a
        method only the app declares (not a framework name), check the labels against every app
        declaration of that name. Returns True when the call was judged."""
        if name in FRAMEWORK_NAMES:
            return False
        ms = [m for m in self.idx.all_member_names.get(name, []) if m.kind in ('func', 'case')] + \
             [m for m in self.idx.globals.get(name, []) if m.kind == 'func']
        if not ms or any(m.kind == 'prop' for m in self.idx.all_member_names.get(name, [])):
            return False
        if implicit:
            ms = [m for m in ms if m.static or m.kind == 'case']
            if not ms:
                return False
        self.U['JUDGED: by name (receiver unknown, name only the app declares)'] += 1
        callables = [m for m in ms if m.params is not None]
        if not callables:
            if args or trailing:
                self.add(at or n, 'label', f'.{name} is an enum case without associated values but is called with arguments',
                         decl='; '.join(f'{m.file}:{m.line}' for m in ms), conf='likely')
            return True
        if any(match(m.params, args, trailing) for m in callables):
            return True
        sigs = '; '.join(m.sig() for m in callables)
        owners = sorted({m.owner or '(global)' for m in callables})
        self.add(at or n, 'label', f'.{name}{self.labels_msg(args, trailing)} matches no app declaration of {name} ({", ".join(owners)}): {sigs}',
                 decl='; '.join(f'{m.file}:{m.line}' for m in callables), conf='likely')
        return True

    def check_overloads(self, n, what, ms, args, trailing):
        callables = [m for m in ms if m.kind in ('func', 'case', 'init', 'subscript') and m.params is not None]
        props = [m for m in ms if m.kind == 'prop']
        if props:
            # calling a stored closure: no labels allowed
            if any(p.func_typed for p in props) and any(a is not None for a in args):
                self.add(n, 'label', f'{what} is a closure property: call it without argument labels', decl=f'{props[0].file}:{props[0].line}')
            if not callables:
                return
        if not callables:
            if any(m.kind == 'case' and m.params is None for m in ms) and (args or trailing):
                self.add(n, 'label', f'{what} is an enum case without associated values but is called with arguments',
                         decl='; '.join(f'{m.file}:{m.line}' for m in ms))
            return
        if any(match(m.params, args, trailing) for m in callables):
            return
        self.report_labels(n, what, [m.params for m in callables], args, trailing, callables)

    def check_nav(self, n):
        """x.member / T.member (not called): the member exists."""
        src = self.src
        tgt = n.child_by_field_name('target')
        suf = n.child_by_field_name('suffix')
        if tgt is None or suf is None:
            return
        sname = [c for c in suf.children if c.type == 'simple_identifier']
        if not sname:
            return
        name = txt(src, sname[0])
        if tgt.type == 'key_path_expression' or tgt.type == 'key_path_string_expression':
            return
        base = self.base_of(tgt, n)
        if base is None:
            return
        self.U['JUDGED: member access on an app type'] += 1
        kind, q = base
        if name.startswith('$'):
            name = name[1:]
        ms = self.idx.members(q, name)
        if ms or self.idx.synthesized(q, name) or f'{q}.{name}' in self.idx.types or name in ('self', 'Type'):
            if ms and kind == 'type' and not any(m.static or m.kind in ('case', 'type', 'init') for m in ms) and self.idx.closed(q):
                # T.member where member is instance-only. (Unapplied method references T.f are legal.)
                if not any(m.kind == 'func' for m in ms):
                    self.add(n, 'member', f'{q}.{name} is an instance member used on the type', decl='; '.join(f'{m.file}:{m.line}' for m in ms))
            return
        if self.idx.closed(q):
            ti = self.idx.types[q]
            self.add(n, 'member', f"{q} has no member '{name}'", decl=f'{ti.file}:{ti.line} ({ti.kind} {q})')

    def text_checks(self):
        src = self.src
        lines = self.lines
        # onChange(of:) with a one-parameter closure
        st = [self.tree.root_node]
        while st:
            n = st.pop()
            st.extend(n.children)
            if n.type == 'call_expression' and n.children[0].type == 'navigation_expression':
                callee = n.children[0]
                suf = callee.child_by_field_name('suffix')
                if suf is None or txt(src, suf) != '.onChange':
                    continue
                ca = call_args(src, n)
                if not ca or 'of' not in ca[1]:
                    continue
                lam = [c for c in n.children[-1].children if c.type in ('lambda_literal', 'annotated_lambda')]
                if not lam:
                    continue
                lt = txt(src, lam[0])
                m = re.match(r'\{\s*(?:\[[^\]]*\]\s*)?\(?\s*([A-Za-z_]\w*)\s*\)?\s+in\b', lt)
                if m:
                    self.add(n, 'onchange', 'onChange(of:) with a one-parameter closure: deprecated in iOS 17 (warning only)',
                             fix=f'{{ _, {m.group(1)} in ... }}', conf='warning')
                if re.match(r'\{\s*\$0', lt) or ('$0' in lt and '$1' not in lt and not re.match(r'\{\s*[^}]*\bin\b', lt)):
                    self.add(n, 'onchange', 'onChange(of:) closure uses $0 only: binds to the deprecated one-parameter form',
                             fix='use { _, new in ... }', conf='warning')
        for i, l in enumerate(lines, 1):
            code = l.split('//')[0]
            for pat in IOS18:
                if re.search(pat, code):
                    self.F.append(dict(file=self.rel, line=i, kind='ios18', msg=f'API newer than iOS 17: /{pat}/',
                                       decl=None, fix='use an iOS 17 API or wrap in if #available(iOS 18, *)', conf='sure', code=l.strip()[:140]))
        # Int(...) of a floating value without an isFinite check in the same function
        st = [self.tree.root_node]
        while st:
            n = st.pop()
            st.extend(n.children)
            if n.type != 'call_expression' or n.children[0].type != 'simple_identifier':
                continue
            nm = txt(src, n.children[0])
            if nm not in ('Int', 'Int32', 'Int64', 'UInt', 'UInt8', 'UInt32'):
                continue
            ca = call_args(src, n)
            if not ca or ca[1] != [None]:
                continue
            arg = txt(src, n.children[-1]).strip()[1:-1].strip()
            if re.fullmatch(r'-?\d+', arg) or re.search(r'\.count\b|\bindex\b|\bInt\(', arg) and not re.search(r'[*/]|rounded|\bDouble\b|\bFloat\b', arg):
                continue
            if re.fullmatch(r'"[^"]*"', arg):
                continue
            # only floating values can be NaN / infinite
            if not re.search(r'rounded\(|/|\bDouble\(|\bCGFloat\(|\bFloat\(|\d\.\d|\.(width|height|x|y)\b', arg):
                continue
            # NaN-safe clamps: min(LIT, max(LIT, v)) / max(LIT, min(LIT, v)) return a literal for NaN
            core = re.sub(r'\.rounded\(\)$', '', arg).strip()
            if re.match(r'^\(?(min|max)\(\s*-?[\d.]+\s*,\s*(min|max)\(\s*-?[\d.]+\s*,', core):
                continue
            # app helpers that always return a finite number (they guard isFinite themselves)
            if re.search(r'\bnormalizedDegrees\(', arg):
                continue
            root = self.member_root(n)
            fn = n
            while fn.parent is not None and fn.type not in ('function_declaration', 'computed_property', 'init_declaration', 'lambda_literal'):
                fn = fn.parent
            body = txt(src, fn)
            if 'isFinite' in body or 'isNaN' in body:
                continue
            mv = re.fullmatch(r'(\w+)\.rounded\(\)', arg)
            if mv and re.search(r'\blet ' + mv.group(1) + r'\s*=\s*[\w.]*normalizedDegrees\(', body):
                continue
            self.F.append(dict(file=self.rel, line=line(n), kind='intconv', msg=f'{nm}({arg[:60]}): traps if the value is NaN or infinite; no isFinite check in this function',
                               decl=None, fix='guard v.isFinite else {...} or use a clamped helper', conf='review', code=lines[line(n) - 1].strip()[:140]))


# ---------------------------------------------------------------------------------------------
def inactive_ranges(src_text):
    """Line ranges inside `#if canImport(RoomPlan|ARKit|UIKit|...)` that the Linux build does not compile."""
    out = []
    stack = []
    for i, l in enumerate(src_text.split('\n'), 1):
        s = l.strip()
        if s.startswith('#if'):
            off = bool(re.search(r'canImport\((RoomPlan|ARKit|UIKit|RealityKit|SceneKit|Charts)\)|os\(iOS\)', s))
            stack.append([i, off])
        elif s.startswith('#else') and stack:
            stack[-1][1] = not stack[-1][1]
            stack[-1][0] = i
            if not stack[-1][1]:
                out.append((stack[-1][0], i))
        elif s.startswith('#endif') and stack:
            st, off = stack.pop()
            if off:
                out.append((st, i))
    return out


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser()
    ap.add_argument('--app', default=os.path.join(here, '..', 'GenSpot'))
    ap.add_argument('--files')
    ap.add_argument('--calibrate', action='store_true')
    ap.add_argument('--old')
    ap.add_argument('--tests', help='GenSpotTests folder (default: ../GenSpotTests next to --app)')
    ap.add_argument('--only', nargs='*')
    ap.add_argument('--show-unjudged', action='store_true')
    a = ap.parse_args()
    app = os.path.abspath(a.app)
    files = []
    for dp, dn, fn in os.walk(app):
        for f in fn:
            if f.endswith('.swift'):
                files.append(os.path.relpath(os.path.join(dp, f), app))
    files.sort()
    compiled = set()
    if a.files:
        for l in open(a.files):
            p = l.split()
            if len(p) >= 2 and p[0] == 'compiled':
                compiled.add(p[1])
    else:
        ok = {'Foundation', 'CoreGraphics', 'simd', 'CoreML', 'CoreLocation', 'UserNotifications', 'Combine'}
        for f in files:
            t = open(os.path.join(app, f)).read()
            t2 = re.sub(r'#if canImport.*?#endif', '', t, flags=re.S)
            imps = set(re.findall(r'^\s*(?:@preconcurrency |@_exported )?import (\w+)', t2, flags=re.M))
            if imps <= ok or f.startswith('App/AppState'):
                compiled.add(f)
    idx = Index()
    parsed = {}
    for f in files:
        src = open(os.path.join(app, f), 'rb').read()
        tree = PARSER.parse(src)
        parsed[f] = (src, tree)
        idx.add_file(os.path.join(app, f), f, src, tree)
    targets = [f for f in files if f not in compiled]
    if a.only:
        targets = [f for f in targets if any(o in f for o in a.only)]
    unj = defaultdict(int)
    ui_find = []
    for f in targets:
        src, tree = parsed[f]
        FileLint(idx, f, src, tree, ui_find, unj).run()
    cal_find = []
    if a.calibrate:
        cu = defaultdict(int)
        for f in sorted(compiled):
            src, tree = parsed[f]
            fl = []
            FileLint(idx, f, src, tree, fl, cu).run()
            rng = inactive_ranges(src.decode('utf8', 'replace'))
            for x in fl:
                if any(s <= x['line'] <= e for s, e in rng):
                    x['inactive'] = True
                if x['kind'] in ('label', 'member', 'parse'):
                    cal_find.append(x)
    def show(fs):
        order = {'parse': 0, 'label': 1, 'member': 2, 'ios18': 3, 'onchange': 4, 'intconv': 5}
        for x in sorted(fs, key=lambda x: (order.get(x['kind'], 9), x['file'], x['line'])):
            print(f"{x['file']}:{x['line']}: [{x['kind']}/{x['conf']}] {x['msg']}" + (f"  (decl {x['decl']})" if x['decl'] else '') + (f"  fix: {x['fix']}" if x.get('fix') else ''))
            print(f"      {x['code']}")
    print(f'== UI files linted: {len(targets)}; app types indexed: {len(idx.types)}')
    show(ui_find)
    print(f'== UI findings: ' + ', '.join(f'{k} {sum(1 for x in ui_find if x["kind"] == k)}' for k in ('parse', 'label', 'member', 'ios18', 'onchange', 'intconv')))
    if a.calibrate:
        act = [x for x in cal_find if not x.get('inactive')]
        print(f'== calibration on {len(compiled)} compiled files: {len(act)} label/member/parse findings in Linux-compiled code'
              f' (+{len(cal_find) - len(act)} inside #if blocks Linux does not compile)')
        show(cal_find)
    if a.show_unjudged:
        print('== calls the lint could not judge (UI files):')
        for k, v in sorted(unj.items(), key=lambda kv: -kv[1]):
            print(f'   {v:5d}  {k}')
    tests = a.tests or os.path.join(app, '..', 'GenSpotTests')
    if os.path.isdir(tests):
        test_isolation(tests, idx, parsed)
    if a.old:
        novel(app, a.old, targets, parsed, idx)


def test_isolation(tests, idx, parsed):
    """Tests run off the main actor. A static member of a SwiftUI View that a test uses must be
    `nonisolated`: with the iOS 18 SDK, View (and so every member of a View type) is @MainActor.
    The Linux check cannot see this (it copies such members into a plain enum)."""
    bad, seen = [], 0
    for f in sorted(os.listdir(tests)):
        if not f.endswith('.swift'):
            continue
        t = open(os.path.join(tests, f), errors='replace').read()
        for m in re.finditer(r'\b([A-Z]\w*)\.([a-z]\w*)', t):
            tname, member = m.group(1), m.group(2)
            q = idx.resolve_type_name(tname)
            if not q or 'View' not in [i.strip() for i in idx.inherits_of(q)]:
                continue
            ms = idx.members(q, member)
            if not ms:
                continue
            seen += 1
            for d in ms:
                if not d.static:
                    continue
                src = parsed[d.file][0].decode('utf8', 'replace').split('\n')
                declline = src[d.line - 1]
                if 'nonisolated' not in declline:
                    ln = t[:m.start()].count('\n') + 1
                    pre = t[:m.start()]
                    k = pre.rfind('func ')
                    # the attribute sits on the line(s) just above `func`
                    mainactor = k >= 0 and '@MainActor' in pre[max(0, pre.rfind('\n', 0, max(0, pre.rfind('\n', 0, k)))):]
                    if not mainactor:
                        bad.append(f'GenSpotTests/{f}:{ln}: {q}.{member} is used by a test but is not nonisolated '
                                   f'(decl {d.file}:{d.line})  fix: mark it nonisolated, or the test @MainActor')
    print(f'== tests: {seen} uses of SwiftUI View static members checked for nonisolated; {len(bad)} findings')
    for b in sorted(set(bad)):
        print(b)


def novel(app, old, targets, parsed, idx):
    """Framework-looking names used in UI files now that appear nowhere in the old copy (check by hand)."""
    oldtxt = ''
    for dp, dn, fn in os.walk(old):
        for f in fn:
            if f.endswith('.swift'):
                oldtxt += open(os.path.join(dp, f), errors='replace').read() + '\n'
    oldwords = set(re.findall(r'[A-Za-z_]\w*', oldtxt))
    declared = set(idx.all_member_names) | set(idx.by_simple) | set(idx.globals)
    print('== names in UI files that the old copy never used and the app does not declare (check against Apple docs):')
    for f in targets:
        src, tree = parsed[f]
        seen = {}
        st = [tree.root_node]
        while st:
            n = st.pop()
            st.extend(n.children)
            if n.type in ('simple_identifier', 'type_identifier'):
                w = txt(src, n).lstrip('$')
                if w in oldwords or w in declared or w in seen:
                    continue
                p = n.parent
                # only names used as callee / member / type / argument label (not new locals)
                if p is not None and p.type in ('navigation_suffix', 'user_type', 'value_argument_label', 'call_expression', 'attribute'):
                    seen[w] = line(n)
        if seen:
            print(f'  {f}: ' + ', '.join(f'{w}@{l}' for w, l in sorted(seen.items(), key=lambda kv: kv[1])))


if __name__ == '__main__':
    sys.setrecursionlimit(5000)
    main()

//! What of a Dart package's sources can shape what build_runner generates for one library, so an edit
//! generates only for the libraries whose output it can change, and most edits for none.
//!
//! A builder writes for the files that carry one of its annotations. It copies their text, and resolves
//! the names in them to declarations elsewhere, of which it reads the signature: a field's type, a
//! superclass, a typedef. It never reads a function's body there. So these count for a library:
//!
//! * the whole text of its files with such an annotation, or with a `part` a builder writes;
//! * the declarations the names in its files lead to, in any file, without function bodies and comments. A
//!   name counts wherever it is written and leads to every declaration called that, so this holds more
//!   than the builders read, never less;
//! * the imports and parts of every library that counts, and the exports that lead to one, which decide
//!   what a name means.
//!
//! What cannot be followed this way counts for every library: a declaration without a name, and an
//! export of a package that is not among the files. A file the grammar does not understand fails, since an
//! annotation in it could go unseen, and its output with it.

use std::cell::OnceCell;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::LazyLock;

use anyhow::{Context as _, Result, bail};
use serde::{Deserialize, Serialize};
use tree_sitter::{Node, Parser};

use crate::digest::Digest;

/// The annotations no builder writes a file for. Any other one needs a trigger in a `build.yaml`, or
/// build_runner would pass over the file without a word ([`refuse_overlooked`]).
const PLAIN: &[&str] = &[
    "Assert",
    "Default",
    "JS",
    "PathParam",
    "immutable",
    "override",
    "protected",
    "visibleForTesting",
];

/// The annotations whose builder writes one file about every library with the other annotation, of which
/// it reads the signatures only.
const COLLECTS: &[(&str, &str)] = &[("AutoRouterConfig", "RoutePage"), ("App", "UseCase")];

/// Where the packages among the files keep what `package:` names.
const PACKAGES: &[(&str, &str)] = &[
    ("package:typewriter_panel/", "panel/lib/"),
    ("package:typewriter_testkit/", "panel/testkit/lib/"),
];

/// What one file declares and what it needs to be understood.
#[derive(Serialize, Deserialize, Clone, Default, Debug)]
struct Source {
    /// The annotations that make a builder write something, without prefix and arguments.
    annotations: BTreeSet<String>,
    /// Whether it has a `part` that a builder writes.
    has_written_part: bool,
    /// The file it is a part of, as written.
    part_of: Option<String>,
    exports: Vec<Export>,
    /// The digest of its `part`, `library` and `import` directives.
    directives: String,
    declarations: Vec<Declaration>,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
struct Export {
    /// The file it names, as written; none when that depends on the platform.
    uri: Option<String>,
    /// The digest of the directive.
    digest: String,
}

#[derive(Serialize, Deserialize, Clone, Debug)]
struct Declaration {
    /// What other code calls it by; an extension also goes by its members. Empty when that is not
    /// known, and then it always counts.
    names: BTreeSet<String>,
    /// The words in its signature, which is its text without function bodies and comments.
    words: BTreeSet<String>,
    /// The digest of its signature.
    digest: String,
}

impl Declaration {
    fn new(names: BTreeSet<String>, signature: &str) -> Self {
        Self {
            names,
            words: words(signature).map(str::to_owned).collect(),
            digest: digest_of(signature),
        }
    }
}

fn digest_of(text: &str) -> String {
    let mut digest = Digest::new();
    digest.update(text.as_bytes());
    digest.hex()
}

impl Source {
    /// Whether a builder writes something about it.
    fn is_annotated(&self) -> bool {
        self.has_written_part || !self.annotations.is_empty()
    }

    /// Whether a builder copies its text, instead of only reading what it declares.
    fn is_copied(&self) -> bool {
        self.has_written_part
            || self
                .annotations
                .iter()
                .any(|it| !COLLECTS.iter().any(|(_, member)| member == it))
    }
}

/// A library build_runner writes for.
#[derive(Serialize, Deserialize, Debug, Clone, PartialEq, Eq)]
pub struct Library {
    /// Its main file, root relative.
    pub file: String,
    /// The digest of everything among the files that can shape what is written for it.
    pub digest: String,
    /// The libraries its output is about, which their builder has to read again to write it.
    pub collects: Vec<String>,
}

/// Files as they were when they were read, each once: a digest of them and what is worked out from them
/// speak of the same text, whatever is edited meanwhile.
pub struct Texts {
    root: PathBuf,
    texts: BTreeMap<String, String>,
}

impl Texts {
    /// Those of `files`, relative to `root`.
    pub fn read<'a>(root: &Path, files: impl IntoIterator<Item = &'a String>) -> Result<Self> {
        let read = |file: &String| {
            let text = fs::read_to_string(root.join(file))
                .with_context(|| format!("cannot read {file}"))?;
            Ok((file.clone(), text))
        };
        Ok(Self {
            root: root.to_owned(),
            texts: files.into_iter().map(read).collect::<Result<_>>()?,
        })
    }

    pub fn iter(&self) -> impl Iterator<Item = (&str, &str)> {
        self.texts
            .iter()
            .map(|(file, text)| (file.as_str(), text.as_str()))
    }

    pub fn of(&self, file: &str) -> Result<&str> {
        self.texts
            .get(file)
            .map(String::as_str)
            .with_context(|| format!("{file} is not among the files that were read"))
    }
}

/// The libraries among `files`, all in `texts`, that build_runner writes something for: the annotated ones
/// that are `own`.
pub fn libraries(
    texts: &Texts,
    files: &BTreeSet<String>,
    own: impl Fn(&str) -> bool,
) -> Result<Vec<Library>> {
    let names: Vec<&str> = files.iter().map(String::as_str).collect();
    let sources = names
        .iter()
        .map(|file| read(texts, file))
        .collect::<Result<Vec<_>>>()?;
    Files::new(&names, &sources).libraries(texts, own)
}

/// Files, the libraries they make up and what leads from one to another, each by its place in a list.
struct Files<'a> {
    names: &'a [&'a str],
    sources: &'a [Source],
    /// The main files of the libraries.
    libraries: Vec<String>,
    /// The library each file belongs to.
    library: Vec<usize>,
    members: Vec<Vec<usize>>,
    /// Every declaration, with the file it is in, file after file.
    declarations: Vec<(usize, &'a Declaration)>,
    /// Those of each library.
    declares: Vec<Vec<usize>>,
    /// What a name can mean anywhere, and what a private one means in its library.
    public: HashMap<&'a str, Vec<usize>>,
    private: HashMap<(usize, &'a str), Vec<usize>>,
    /// The declarations each one's words lead to, once somebody asked.
    leads_to: Vec<OnceCell<Vec<usize>>>,
    /// The exports of each library, by the file they are in and their place in it.
    exported_by: Vec<Vec<(usize, usize)>>,
    /// The exports of what is not among the files.
    leaving: Vec<(usize, usize)>,
}

impl<'a> Files<'a> {
    fn new(names: &'a [&'a str], sources: &'a [Source]) -> Self {
        let mains: Vec<String> = names
            .iter()
            .zip(sources)
            .map(|(file, source)| match &source.part_of {
                Some(main) => beside(file, main),
                None => (*file).to_owned(),
            })
            .collect();
        let libraries: Vec<String> = mains
            .iter()
            .cloned()
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect();
        let place = |main: &String| libraries.binary_search(main).ok();
        let library: Vec<usize> = mains.iter().filter_map(place).collect();
        let mut members = vec![Vec::new(); libraries.len()];
        let mut declares = vec![Vec::new(); libraries.len()];
        let mut exported_by = vec![Vec::new(); libraries.len()];
        let mut leaving = Vec::new();
        let mut declarations = Vec::new();
        let mut public: HashMap<_, Vec<_>> = HashMap::new();
        let mut private: HashMap<_, Vec<_>> = HashMap::new();
        for (file, source) in sources.iter().enumerate() {
            members[library[file]].push(file);
            for declaration in &source.declarations {
                let at = declarations.len();
                declarations.push((file, declaration));
                declares[library[file]].push(at);
                for name in &declaration.names {
                    if name.starts_with('_') {
                        let name = (library[file], name.as_str());
                        private.entry(name).or_default().push(at);
                    } else {
                        public.entry(name.as_str()).or_default().push(at);
                    }
                }
            }
            for (index, export) in source.exports.iter().enumerate() {
                match target(names[file], export).as_ref().and_then(place) {
                    Some(target) => exported_by[target].push((file, index)),
                    None => leaving.push((file, index)),
                }
            }
        }
        Self {
            leads_to: vec![OnceCell::new(); declarations.len()],
            names,
            sources,
            libraries,
            library,
            members,
            declarations,
            declares,
            public,
            private,
            exported_by,
            leaving,
        }
    }

    fn libraries(&self, texts: &Texts, own: impl Fn(&str) -> bool) -> Result<Vec<Library>> {
        // The annotated files of each library.
        let annotated: BTreeMap<usize, Vec<usize>> = self
            .members
            .iter()
            .map(|files| {
                files
                    .iter()
                    .copied()
                    .filter(|file| self.sources[*file].is_annotated() && own(self.names[*file]))
                    .collect::<Vec<_>>()
            })
            .enumerate()
            .filter(|(_, files)| !files.is_empty())
            .collect();
        let uses = |files: &[usize], annotation: &str| {
            files
                .iter()
                .any(|file| self.sources[*file].annotations.contains(annotation))
        };
        let mut libraries = Vec::new();
        for (library, files) in &annotated {
            let collects: Vec<usize> = COLLECTS
                .iter()
                .filter(|(collector, _)| uses(files, collector))
                .flat_map(|(_, member)| {
                    annotated
                        .iter()
                        .filter(|(_, files)| uses(files, member))
                        .map(|(library, _)| *library)
                })
                .collect();
            let mut digest = Digest::new();
            for file in files {
                if self.sources[*file].is_copied() {
                    let text = texts.of(self.names[*file])?;
                    digest.update_named(self.names[*file], text.as_bytes());
                }
            }
            let roots: Vec<usize> = collects.iter().copied().chain([*library]).collect();
            self.digest_what_counts(&roots, &mut digest);
            libraries.push(Library {
                file: self.libraries[*library].clone(),
                digest: digest.hex(),
                collects: collects
                    .into_iter()
                    .map(|it| self.libraries[it].clone())
                    .collect(),
            });
        }
        Ok(libraries)
    }

    /// Adds what the names in the libraries `roots` lead to and what decides what they mean.
    fn digest_what_counts(&self, roots: &[usize], digest: &mut Digest) {
        let nameless = |at: &usize| self.declarations[*at].1.names.is_empty();
        let mut counts = vec![false; self.declarations.len()];
        let mut open: Vec<usize> = (0..self.declarations.len()).filter(nameless).collect();
        open.extend(roots.iter().flat_map(|library| &self.declares[*library]));
        let mut libraries = vec![false; self.libraries.len()];
        for library in roots {
            libraries[*library] = true;
        }
        while let Some(at) = open.pop() {
            if !std::mem::replace(&mut counts[at], true) {
                open.extend(self.leads_to(at));
                libraries[self.library[self.declarations[at].0]] = true;
            }
        }
        for (at, (file, declaration)) in self.declarations.iter().enumerate() {
            if counts[at] {
                digest.update_named(self.names[*file], declaration.digest.as_bytes());
            }
        }
        for (file, source) in self.sources.iter().enumerate() {
            if libraries[self.library[file]] {
                digest.update_named(self.names[file], source.directives.as_bytes());
            }
        }

        // What is exported leads to what exports that, and from there on.
        let mut exports: BTreeSet<_> = self.leaving.iter().copied().collect();
        for (file, _) in &self.leaving {
            libraries[self.library[*file]] = true;
        }
        let mut open: Vec<usize> = (0..libraries.len()).filter(|it| libraries[*it]).collect();
        while let Some(library) = open.pop() {
            for (file, index) in &self.exported_by[library] {
                exports.insert((*file, *index));
                if !std::mem::replace(&mut libraries[self.library[*file]], true) {
                    open.push(self.library[*file]);
                }
            }
        }
        for (file, index) in exports {
            let export = &self.sources[file].exports[index];
            digest.update_named(self.names[file], export.digest.as_bytes());
        }
    }

    fn leads_to(&self, at: usize) -> &[usize] {
        self.leads_to[at].get_or_init(|| {
            let (file, declaration) = self.declarations[at];
            let mut found = BTreeSet::new();
            for word in &declaration.words {
                let meant = if word.starts_with('_') {
                    self.private.get(&(self.library[file], word.as_str()))
                } else {
                    self.public.get(word.as_str())
                };
                found.extend(meant.into_iter().flatten().copied());
            }
            found.into_iter().collect()
        })
    }
}

/// The file `export` in `file` names, when it is in a package of this repository.
fn target(file: &str, export: &Export) -> Option<String> {
    let uri = export.uri.as_deref()?;
    if let Some(path) = PACKAGES
        .iter()
        .find_map(|(package, folder)| Some(format!("{folder}{}", uri.strip_prefix(package)?)))
    {
        return Some(path);
    }
    (!uri.contains(':')).then(|| beside(file, uri))
}

/// Fails on a file of `files`, all in `texts` as `build_yaml` is, whose annotation asks for generated code that build_runner would not
/// write, since it says nothing about those: the annotation triggers no builder in `build_yaml`, or the
/// file is not `built`.
pub fn refuse_overlooked(
    texts: &Texts,
    files: &BTreeSet<String>,
    built: impl Fn(&str) -> bool,
    build_yaml: &str,
) -> Result<()> {
    let triggers: BTreeSet<&str> = texts
        .of(build_yaml)?
        .lines()
        .filter_map(|line| line.trim().strip_prefix("- annotation "))
        .map(str::trim)
        .collect();
    for file in files {
        for annotation in read(texts, file)?.annotations {
            if !triggers.contains(annotation.as_str()) {
                bail!(
                    "{file} uses @{annotation}, which no trigger in {build_yaml} names, so no builder \
                     would run for it. Add the trigger, or add it to the plain annotations in \
                     xtask/src/dart_inputs.rs when no builder reads it"
                );
            }
            if !built(file) {
                bail!(
                    "{file} uses @{annotation}, but build_runner only generates below lib. Move what it \
                     annotates there"
                );
            }
        }
    }
    Ok(())
}

/// How the files build_runner writes beside a library end, after its name without `.dart`.
pub const WRITTEN: [&str; 4] = [
    ".g.dart",
    ".freezed.dart",
    ".gr.dart",
    ".directories.g.dart",
];

/// Where a worktree keeps what each file declares, since parsing them all takes seconds.
const KEPT: &str = ".xtask/dart-inputs";

/// A digest of what reads the files, this code and the grammar, for whatever keeps what came of it.
pub static READER: LazyLock<String> = LazyLock::new(|| reader(include_str!("../Cargo.lock")));

fn reader(lock: &str) -> String {
    let mut digest = Digest::new();
    digest.update(include_bytes!("dart_inputs.rs"));
    let grammar = [
        "\nname = \"tree-sitter\"\n",
        "\nname = \"tree-sitter-dart\"\n",
    ];
    for package in lock.split("[[package]]") {
        if grammar.iter().any(|name| package.starts_with(name)) {
            digest.update(package.trim().as_bytes());
        }
    }
    digest.hex()
}

#[derive(Serialize, Deserialize)]
struct Kept {
    /// Of the file's contents and of what read them ([`READER`]).
    digest: String,
    source: Source,
}

/// What `file` declares, parsed only when it changed since the last time.
fn read(texts: &Texts, file: &str) -> Result<Source> {
    let text = texts.of(file)?;
    let root = &texts.root;
    let mut digest = Digest::new();
    digest.update(READER.as_bytes());
    digest.update(text.as_bytes());
    let digest = digest.hex();
    let path = root.join(KEPT).join(format!("{file}.json"));
    if let Some(kept) = fs::read(&path)
        .ok()
        .and_then(|it| serde_json::from_slice::<Kept>(&it).ok())
        .filter(|kept| kept.digest == digest)
    {
        return Ok(kept.source);
    }
    let kept = Kept {
        digest,
        source: parse(file, text)?,
    };
    // By a rename, so another run never reads half of one.
    let partial = path.with_extension(std::process::id().to_string());
    fs::create_dir_all(path.parent().unwrap_or(root))
        .and_then(|()| fs::write(&partial, serde_json::to_vec(&kept)?))
        .and_then(|()| fs::rename(&partial, &path))
        .with_context(|| format!("cannot write {}", path.display()))?;
    Ok(kept.source)
}

fn parse(file: &str, text: &str) -> Result<Source> {
    let mut parser = Parser::new();
    parser
        .set_language(&tree_sitter_dart::LANGUAGE.into())
        .expect("the Dart grammar fits the parser");
    let tree = parser
        .parse(text, None)
        .expect("a parser with a language and no time limit parses");
    let root = tree.root_node();
    if root.has_error() {
        bail!(
            "{file} does not parse at line {}, so an annotation in it could go unseen. When its syntax is \
             right, the grammar is too old for it: upgrade tree-sitter-dart in xtask/Cargo.toml",
            line_of_error(root)
        );
    }
    let mut source = Source::default();
    let mut directives = String::new();
    annotations(root, text, &mut source.annotations);
    let mut cursor = root.walk();
    for node in root.named_children(&mut cursor) {
        let signature = signature(node, text);
        match node.kind() {
            // The grammar's word for a comment between two declarations.
            _ if node.is_extra() => {}
            "import_or_export" if signature.starts_with("export") => {
                let mut quoted = signature.split(['"', '\'']).skip(1).step_by(2);
                source.exports.push(Export {
                    uri: quoted
                        .next()
                        .map(str::to_owned)
                        .filter(|_| quoted.next().is_none()),
                    digest: digest_of(&signature),
                });
            }
            "part_of_directive" => {
                source.part_of = signature.split(['"', '\'']).nth(1).map(str::to_owned);
            }
            "import_or_export" | "part_directive" | "library_name" => {
                source.has_written_part |= node.kind() == "part_directive"
                    && WRITTEN.iter().any(|written| signature.contains(written));
                directives.push_str(&signature);
                directives.push('\n');
            }
            _ => source
                .declarations
                .push(Declaration::new(names(node, text), &signature)),
        }
    }
    source.directives = digest_of(&directives);
    Ok(source)
}

/// The line of the first thing below `node`, which has an error, that the grammar could not place.
fn line_of_error(node: Node) -> usize {
    let mut cursor = node.walk();
    let inner = node
        .children(&mut cursor)
        .find(|child| child.has_error() && !node.is_error());
    match inner {
        Some(child) => line_of_error(child),
        None => node.start_position().row + 1,
    }
}

fn text_of<'a>(node: Node, text: &'a str) -> &'a str {
    &text[node.byte_range()]
}

fn annotations(node: Node, text: &str, found: &mut BTreeSet<String>) {
    if node.kind() == "annotation"
        && let Some(name) = node.child_by_field_name("name")
    {
        // `prefix.Name` and `Name.constructor` look the same; a type starts with a capital.
        let mut parts = text_of(name, text).split('.').map(str::trim).peekable();
        let mut last = "";
        while let Some(part) = parts.next() {
            last = part;
            if parts.peek().is_some() && part.starts_with(|it: char| it.is_uppercase()) {
                break;
            }
        }
        if !PLAIN.contains(&last) {
            found.insert(last.to_owned());
        }
    }
    let mut cursor = node.walk();
    for child in node.named_children(&mut cursor) {
        annotations(child, text, found);
    }
}

/// The text of `node` with one space between its tokens, without comments and function bodies.
fn signature(node: Node, text: &str) -> String {
    fn add(node: Node, text: &str, signature: &mut String) {
        match node.kind() {
            _ if node.is_extra() => {}
            "function_body" => signature.push_str("{} "),
            // The spaces inside a string are part of it.
            "string_literal" => {
                signature.push_str(text_of(node, text));
                signature.push(' ');
            }
            _ if node.child_count() == 0 => {
                signature.push_str(text_of(node, text));
                signature.push(' ');
            }
            _ => {
                let mut cursor = node.walk();
                for child in node.children(&mut cursor) {
                    add(child, text, signature);
                }
            }
        }
    }
    let mut signature = String::new();
    add(node, text, &mut signature);
    signature.truncate(signature.trim_end().len());
    signature
}

/// The names other code uses for the top level declaration `node`.
fn names(node: Node, text: &str) -> BTreeSet<String> {
    let mut names = BTreeSet::new();
    match node.kind() {
        // An extension applies where a member is named, or where an operator is written.
        "extension_declaration" => {
            declared_names(node, text, &mut names);
            if let Some(body) = node.child_by_field_name("body")
                && !member_names(body, text, &mut names)
            {
                names.clear();
            }
        }
        "type_alias" => {
            let mut cursor = node.walk();
            let name = node
                .named_children(&mut cursor)
                .find(|child| child.kind() == "type_identifier");
            names.extend(name.map(|it| text_of(it, text).to_owned()));
        }
        _ => declared_names(node, text, &mut names),
    }
    names
}

/// The `name` of `node`, of its signature, or of each variable it lists.
fn declared_names(node: Node, text: &str, names: &mut BTreeSet<String>) {
    if let Some(name) = node.child_by_field_name("name") {
        names.extend(
            text_of(name, text)
                .split(['<', '.'])
                .next()
                .map(|it| it.trim().to_owned()),
        );
        return;
    }
    let mut cursor = node.walk();
    for child in node.named_children(&mut cursor) {
        if matches!(
            child.kind(),
            "function_signature"
                | "getter_signature"
                | "setter_signature"
                | "initialized_identifier_list"
                | "initialized_identifier"
                | "static_final_declaration_list"
                | "static_final_declaration"
        ) {
            declared_names(child, text, names);
        }
    }
}

/// Adds the names of the members below `node`. False when one of them is an operator.
fn member_names(node: Node, text: &str, names: &mut BTreeSet<String>) -> bool {
    let mut cursor = node.walk();
    node.named_children(&mut cursor)
        .all(|child| match child.kind() {
            "operator_signature" => false,
            "function_body" => true,
            "function_signature"
            | "getter_signature"
            | "setter_signature"
            | "initialized_identifier"
            | "static_final_declaration" => {
                declared_names(child, text, names);
                true
            }
            _ => member_names(child, text, names),
        })
}

/// Every word in `text` that can be a name, those inside strings too: `"$name"` reads one.
fn words(text: &str) -> impl Iterator<Item = &str> {
    text.split(|it: char| !(it.is_alphanumeric() || it == '_' || it == '$'))
        .flat_map(|word| [word, word.trim_start_matches('$')])
        .filter(|word| !word.is_empty())
}

/// The file `written`, as a directive in `file` names it, root relative.
fn beside(file: &str, written: &str) -> String {
    let mut path: Vec<&str> = file.split('/').collect();
    path.pop();
    for part in written.split('/') {
        match part {
            "." => {}
            ".." => {
                path.pop();
            }
            _ => path.push(part),
        }
    }
    path.join("/")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_support::{TempRoot, refusal};

    const MODEL: &str = r#"import "package:panel/panel.dart";
part "model.freezed.dart";

@freezed
abstract class Model with _$Model {
  const factory Model(Names names, Shape shape) = _Model;
  int count() => 1;
}
"#;
    const NAMES: &str = "typedef Names = List<String>;\n";
    const SHAPE: &str = "class Shape extends Base {\n  int sides() {\n    return 4;\n  }\n}\n";
    const BASE: &str = "class Base {\n  Base(this.size);\n  final int size;\n}\n";
    const CARD: &str = r#"import "package:panel/panel.dart";

/// A card.
class Card extends StatelessWidget {
  const Card({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(title);
  }
}
"#;
    const PAGE: &str = r#"@RoutePage()
class HomePage extends Page {
  const HomePage({super.key});
  Widget build() => Text("home");
}
"#;
    const ROUTER: &str = "part \"router.gr.dart\";\n@AutoRouterConfig()\nclass Router {}\n";
    const PAGE_BASE: &str = "class Page {\n  const Page({this.key});\n  final Key? key;\n}\n";
    const BARREL: &str = "export \"card.dart\";\nexport \"names.dart\";\nexport \"shape.dart\";\n";

    /// A package with a model, a page, a router and what they read, and a card none of them knows.
    fn package() -> TempRoot {
        let root = TempRoot::new();
        for (file, text) in [
            ("model", MODEL),
            ("names", NAMES),
            ("shape", SHAPE),
            ("base", BASE),
            ("card", CARD),
            ("home", PAGE),
            ("page", PAGE_BASE),
            ("router", ROUTER),
            ("stack", "class Stack {}\n"),
            ("panel", BARREL),
        ] {
            root.write(&format!("panel/lib/{file}.dart"), text);
        }
        root
    }

    fn files(root: &TempRoot) -> BTreeSet<String> {
        fs::read_dir(root.path("panel/lib"))
            .unwrap()
            .map(|file| {
                format!(
                    "panel/lib/{}",
                    file.unwrap().file_name().into_string().unwrap()
                )
            })
            .collect()
    }

    fn texts(root: &TempRoot) -> Texts {
        Texts::read(&root.ctx.root, &files(root)).unwrap()
    }

    fn digests(root: &TempRoot) -> BTreeMap<String, String> {
        libraries(&texts(root), &files(root), |_| true)
            .unwrap()
            .into_iter()
            .map(|it| (it.file, it.digest))
            .collect()
    }

    /// The libraries whose output can change when `from` becomes `to` in `file`.
    fn generates(file: &str, from: &str, to: &str) -> Vec<String> {
        let root = package();
        let before = digests(&root);
        let path = format!("panel/lib/{file}.dart");
        let text = fs::read_to_string(root.path(&path)).unwrap();
        assert!(text.contains(from), "{file} has no {from:?}");
        root.write(&path, &text.replacen(from, to, 1));
        digests(&root)
            .into_iter()
            .filter(|(library, digest)| before.get(library) != Some(digest))
            .map(|(library, _)| {
                library["panel/lib/".len()..library.len() - ".dart".len()].to_owned()
            })
            .collect()
    }

    #[test]
    fn an_edit_no_builder_can_see_generates_nothing() {
        for (file, from, to) in [
            ("card", "Text(title)", "Text(title.trim())"),
            ("card", "/// A card.", "/// A card with a title."),
            (
                "card",
                "final String title;",
                "final String title;\n  final int? size;",
            ),
            ("card", "import", "import \"dart:math\";\nimport"),
            ("card", "/// A card.", "class Pile {}\n"),
            // A new file in the barrel.
            ("panel", "export", "export \"stack.dart\";\nexport"),
            // The model names these, but no builder reads how they work.
            ("shape", "return 4;", "return 5;"),
            ("names", ";\n", ";\n// The names of a model.\n"),
            (
                "names",
                "typedef",
                "extension Shorter on Card {\n  int get brief => 1;\n}\ntypedef",
            ),
            // A page is only read for how it is made.
            ("home", "Text(\"home\")", "Text(\"start\")"),
        ] {
            assert_eq!(
                generates(file, from, to),
                [""; 0],
                "{file}: {from:?} to {to:?}"
            );
        }
    }

    #[test]
    fn an_edit_a_builder_can_see_generates_the_libraries_it_shapes() {
        let model = ["model"].as_slice();
        let pages = ["home", "router"].as_slice();
        for (file, from, to, expected) in [
            // All of an annotated file: a provider's hash covers its body, freezed copies comments.
            ("model", "=> 1", "=> 2", model),
            ("model", "@freezed", "/// A model.\n@freezed", model),
            // What its names lead to, however far.
            ("names", "List<String>", "Set<String>", model),
            ("shape", "int sides", "double sides", model),
            ("shape", "extends Base", "extends Other", model),
            ("base", "final int size", "final double size", model),
            // What a name means.
            ("card", "class Card", "class Shape {}\nclass Card", model),
            ("panel", "export \"names.dart\";\n", "", model),
            ("names", "typedef", "import \"other.dart\";\ntypedef", model),
            (
                "card",
                "class Card",
                "extension Sizes on Base {\n  int get size => 1;\n}\nclass Card",
                model,
            ),
            // The router is about every page.
            ("home", "super.key", "super.key, this.id", pages),
            ("page", "Key? key", "String? key", pages),
            ("router", "class Router", "class AppRouter", &["router"]),
            // A file that asks for generated code from now on.
            ("card", "class Card", "@freezed\nclass Card", &["card"]),
            ("card", "/// A card.", "part \"card.g.dart\";\n", &["card"]),
            (
                "card",
                "class Card",
                "@RoutePage()\nclass Card",
                &["card", "router"],
            ),
        ] {
            assert_eq!(
                generates(file, from, to),
                expected,
                "{file}: {from:?} to {to:?}"
            );
        }
    }

    #[test]
    fn a_declaration_that_moves_to_another_file_counts() {
        let root = package();
        let before = digests(&root);
        root.write("panel/lib/moved.dart", SHAPE);
        fs::remove_file(root.path("panel/lib/shape.dart")).unwrap();
        assert_ne!(
            digests(&root)["panel/lib/model.dart"],
            before["panel/lib/model.dart"]
        );
    }

    #[test]
    fn a_file_the_grammar_does_not_understand_is_named_with_the_line() {
        // Its annotation would go unseen, and a story would leave the widgetbook without a word.
        let root = package();
        root.write(
            "panel/lib/card.dart",
            "class Card {}\n\n@UseCase(name: \"a\"\nWidget a() => b();\n",
        );
        let refused = refusal(libraries(&texts(&root), &files(&root), |_| true));
        assert!(
            refused.starts_with("panel/lib/card.dart does not parse at line 3"),
            "{refused}"
        );
    }

    #[test]
    fn an_edit_after_the_files_were_read_changes_nothing() {
        let root = package();
        let texts = texts(&root);
        let before = libraries(&texts, &files(&root), |_| true).unwrap();
        root.write("panel/lib/model.dart", &MODEL.replace("=> 1", "=> 2"));
        fs::remove_dir_all(root.path(KEPT)).unwrap();
        assert_eq!(libraries(&texts, &files(&root), |_| true).unwrap(), before);
    }

    #[test]
    fn another_grammar_reads_every_file_again() {
        let lock = |dart: &str, other: &str| {
            reader(&format!(
                "version = 4\n\n[[package]]\nname = \"tree-sitter\"\nversion = \"1\"\n\n\
                 [[package]]\nname = \"tree-sitter-dart\"\nversion = \"{dart}\"\n\n\
                 [[package]]\nname = \"tree-sitter-rust\"\nversion = \"{other}\"\n"
            ))
        };
        assert_ne!(lock("1", "1"), lock("2", "1"));
        assert_eq!(lock("1", "1"), lock("1", "2"));
        // The names above are those of the real lock file.
        let real = include_str!("../Cargo.lock");
        assert_ne!(
            reader(real),
            reader(&real.replace("tree-sitter-dart", "gone"))
        );
        assert_ne!(
            reader(real),
            reader(&real.replace("\"tree-sitter\"", "\"gone\""))
        );
    }

    #[test]
    fn an_export_of_another_package_counts_for_every_library() {
        // What it brings in is not among the files.
        let root = package();
        root.write(
            "panel/lib/others.dart",
            "export \"package:clock/clock.dart\";\n",
        );
        let before = digests(&root);
        root.write(
            "panel/lib/panel.dart",
            &format!("{BARREL}export \"others.dart\";\n"),
        );
        let after = digests(&root);
        assert!(
            after
                .iter()
                .all(|(library, digest)| before[library] != *digest)
        );
    }

    #[test]
    fn the_libraries_of_another_package_are_not_written_for_and_count_by_their_names() {
        // The testkit builds on the panel's sources, and generates nothing for them.
        let root = package();
        let own = |file: &str| file.ends_with("home.dart");
        let home = || libraries(&texts(&root), &files(&root), own).unwrap();
        let before = home();
        assert_eq!(before.len(), 1);
        root.write("panel/lib/model.dart", &MODEL.replace("=> 1", "=> 2"));
        assert_eq!(home(), before);
        root.write("panel/lib/page.dart", &PAGE_BASE.replace("Key?", "String?"));
        assert_ne!(home(), before);
    }

    #[test]
    fn an_annotated_file_build_runner_would_pass_over_is_named() {
        let root = package();
        root.write(
            "panel/build.yaml",
            "triggers:\n  freezed:freezed:\n    - annotation freezed\n",
        );
        let refuse = |files: &[&str]| {
            let files = files.iter().map(|it| (*it).to_owned()).collect();
            let build_yaml = "panel/build.yaml".to_owned();
            let texts = Texts::read(&root.ctx.root, [&build_yaml].into_iter().chain(&files))?;
            let built = |file: &str| file.starts_with("panel/lib/");
            refuse_overlooked(&texts, &files, built, &build_yaml)
        };
        refuse(&["panel/lib/model.dart", "panel/lib/card.dart"]).unwrap();

        let unknown = refusal(refuse(&["panel/lib/home.dart"]));
        assert!(
            unknown.contains("panel/lib/home.dart uses @RoutePage"),
            "{unknown}"
        );
        root.write("panel/test/model_test.dart", MODEL);
        let outside = refusal(refuse(&["panel/test/model_test.dart"]));
        assert!(
            outside.contains("panel/test/model_test.dart uses @freezed"),
            "{outside}"
        );
    }

    #[test]
    fn an_annotation_is_known_by_its_name_without_prefix_constructor_or_arguments() {
        let source = parse(
            "a.dart",
            "@widgetbook.UseCase(name: \"a\")\nWidget a() => b();\n\
             @Freezed.custom()\nclass C {}\n\
             class D {\n  @override\n  int get e => 1;\n}\n",
        )
        .unwrap();
        assert_eq!(
            source.annotations,
            ["Freezed", "UseCase"].map(str::to_owned).into()
        );
    }
}

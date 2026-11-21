# CLAUDE.md — Project Guide for AI Assistants

## Project Overview

This is a **Dart/Flutter monorepo** containing reusable library packages for embedded systems GUI applications. The primary packages are:

- **`packages/cmdr`** — Flutter widgets, controllers, connection interfaces, file storage, settings, and var_notifier state management.
- **`packages/struct_data`** — Pure Dart library for binary data manipulation: bit/byte structs, typed fields, serialization, binary codecs, and word-level operations.

These libraries are **general-purpose, framework-level** packages designed to be consumed by downstream application projects.

---
 
## Core Principles
- **Expression through code**: Use code as the language to express what its doing. Favor code that expresses itself over extensive comments.
- **Declarative functions**. Favor less local variables. e.g. function body should look like the equation in its docstring, not reconstruct it.
  Essential logic in its own function; error checking composes around it.
- **Adding logic is a decision**: removing logic from a function needs no case, adding it to a working one does. A check for correctness, not a repair, wraps the function in another one, so the original keeps its direct expression.
### Documentation
- Keep comments concise. Comments are reserved for points that the code cannot express, not what the code is doing.
- Use visualizations with mermaid diagrams in a separate markdown file for describing what the code is doing
- Extensive descriptions go in a separate markdown file, such as architecture notes.
- Markdown stays in `.md` files: a doc comment keeps prose, `[Identifier]` links, backtick literals and short code samples, never a diagram or a `##` section, and points to the `.md` that has them.
- The library stands alone: nothing here names a consumer or another repository. A module's notes ship with its package.

---

## Repository Structure

```
./
├── pubspec.yaml               # pub workspace root for both packages
├── analysis_options.yaml      # shared rules (primary constructors, formatter, excludes); each package includes it after its base set
├── packages/
│   ├── cmdr/lib/              # barrels: cmdr, connection, mot_connection, file_storage, interfaces, models, settings, type_ext, types, var_notifier, widgets
│   │   ├── connection/
│   │   │   ├── base/          # Link, Protocol, ProtocolSocket
│   │   │   ├── links/         # SerialLink
│   │   │   ├── mot_connection/ # MotConnection, MotPacketCodec and its payload table, MotProtocolSocket
│   │   │   └── view/          # SerialLinkView widget
│   │   ├── file_storage/      # FileStorage, FileStorageNotifier, HexFileStorage, CsvFileStorage, JsonFileStorage, views
│   │   ├── interfaces/        # PropertyFilter, Stringifier; value_viewer.dart parked
│   │   ├── models/            # ADC config, surface speed, thermistor, voltage
│   │   ├── settings/          # Setting, SettingsController, SharedPrefService, setting views
│   │   ├── var_notifier/      # VarNotifier, VarKey, VarCache, VarCacheController / VarStreamController / VarSingleController, ServiceIO, VarContext
│   │   │   └── widgets/       # VarIOField, VarMenu, VarWidget, VarInputDialog
│   │   └── widgets/
│   │       ├── app_general/   # BottomSheetButton, DriveShift, Logo*
│   │       ├── data_views/    # MapFormFields, MapTable, SingleSelectChips, MultiSelectChips
│   │       ├── dialog/        # Dialog, DialogAnchor
│   │       ├── flyweight_menu/ # FlyweightMenuSource, FlyweightMenu, anchors
│   │       ├── io_field/      # IOField, IOFieldConfig (selectable_io_field.dart parked)
│   │       ├── layouts/       # Layout helpers
│   │       ├── main_menu/     # MainMenu + MainMenuController
│   │       ├── time_chart/    # ChartController, chart data, legend, style, file, TimeChart
│   │       └── num_input_formatters.dart
│   │
│   └── struct_data/
│       ├── lib/
│       │   ├── struct_data.dart   # barrel: structs, codecs, serialization, utilities
│       │   ├── packet.dart        # barrel: the packet framework
│       │   ├── utilities/         # TypeKey, extensions, Slicer / Sliceable: dart-only, importable file by file
│       │   └── src/
│       │       ├── binary_format/ # BinaryCodec, BinaryFormat, BinaryQuantityCodec
│       │       ├── bits/          # Bits, BitField, BitStruct, BitsMap, BoolMap
│       │       ├── bytes/         # ByteStruct, ByteData array access (arrayAt), TypedDataBuffer, TypedField
│       │       ├── general/       # Struct, Enumerated, Serializable, Binarizable, EnumMap, IndexMap, enum codecs
│       │       ├── models/        # Version
│       │       ├── packet/        # Packet, PacketCodec, PacketId, PacketBuffer, HeaderParser, PacketTransformer; packet_payload.md
│       │       ├── word/          # Word, WordStruct
│       │       └── type_markers.dart # dart:ffi native types as size markers
│       ├── doc/                   # packet_design.md
│       ├── example/               # main.dart, benchmark.dart, lib/packet_payload_example.dart; own analysis_options.yaml (avoid_print off)
│       └── test/
```

---

## Build & Run Commands

```bash
# Get dependencies for both packages (the repo root is the pub workspace root)
flutter pub get

# Analyze code (from the root, both packages)
dart analyze
flutter analyze

# Run tests, per package
cd packages/struct_data && dart test     # pure Dart
cd packages/cmdr && flutter test         # Flutter

# Run tests in a specific file, from its package folder
dart test test/path/to/test.dart
flutter test test/path/to/test.dart

# Format only the files you changed: a blanket `dart format .` reflows hand-laid-out code
dart format <files>
```

---

## Code Style & Conventions

### Language & Framework
- **Dart 3.x** with sound null safety
- **Flutter** for widget packages
- Minimum SDK constraints defined in each package's `pubspec.yaml`

### Naming
- Effective Dart, except enums that mirror firmware ids (`MotPacketRequestId`, `MotPacketControlId`, …): they keep the C names and order of the Mot protocol.

### Architecture Patterns
- **VarNotifier pattern**: Reactive state management using `VarNotifier`, `VarKey`, `VarCache`, and the controllers (`VarCacheController`, `VarStreamController`, `VarSingleController`). This is the primary state management approach — prefer it over raw `ValueNotifier`/`ChangeNotifier` for domain values.
- **Service/Controller/View separation**: Settings module demonstrates this split — `SharedPrefService` (persistence), `SettingsController` (logic), `SettingWidgetsList` / `SettingFieldTile` (UI).
- **Protocol abstraction**: `Protocol(link, codec)` puts a `Link` (transport) under a `PacketCodec` (wire format, struct_data `packet/`), whose `transformer` frames the Rx stream. A new transport extends `Link`; a new wire format is a `PacketCodec`.
- **Struct-based binary data**: Use `BitStruct`, `ByteStruct`, `WordStruct` for memory-mapped binary layouts. Use `TypedField` for individual typed fields within structs.
- **EnumMap / IndexMap**: Prefer `EnumMap<E, V>` for enum-keyed collections and `IndexMap` for index-keyed collections over raw `Map`.
- **Serializable**: `typedef Serializable<K> = StructBase<K, Object?>`, keyed by its field enum; JSON through the `toJson` / `fromJson` extensions.

### Widget Conventions
- Reusable widgets live in `cmdr/lib/widgets/` organized by feature subdirectory.
- `IOField<T>` is the input/output field interface, built from an `IOFieldConfig<T>` (`IOFieldReader`, `IOFieldText`, `IOFieldMenu`, `IOFieldSwitch`, `IOFieldSlider`); compose with it as `VarIOField` does.
- Use `FlyweightMenuSource` for context menus with shared menu item definitions: each menu is a `FlyweightMenu` from `source.create()`, bound at creation (the app's decision 0006).
- `DialogAnchor` pattern for anchored dialogs and popups.

### Binary Data Conventions
- Use `Bits` for raw bit manipulation utilities.
- `BinaryFormat` / `BinaryCodec` for encoding/decoding typed values to/from binary.
- `BinaryQuantityCodec` (`quantity_format.dart`) for values with physical units; `encode` clamps to the format's `binaryRange`.
- `Slicer` / `Sliceable` (`slice.dart`) for zero-copy sub-views of data.
- `ByteData.arrayAt` (`typed_array.dart`) for typed sub-views, and `TypedDataBuffer` for frame assembly.
- Prefer `num_ext.dart` and `basic_ext.dart` extensions over standalone utility functions.

### File Storage
- `FileStorage<T>` is the base; `HexFileStorage` (`binary_file_storage.dart`, with the `FirmwareFileStorage` mixin), `CsvFileStorage` and `JsonFileStorage` specialise it per format.
- `FileStorageNotifier` is a mixin that adds change notification to a `FileStorage` for reactive UI binding.

### General Rules
- **No `dynamic`** unless absolutely necessary for interop.
- **Prefer `final`** for local variables and fields that don't change after initialization.
- **Prefer `const` constructors** for widgets and immutable objects.
- **Avoid `as` casts** — use pattern matching or type checks.
- **Extension methods** are preferred for adding functionality to existing types (see cmdr `interfaces/`, struct_data `utilities/basic_ext.dart`, `utilities/num_ext.dart`).
- **Keep packages independent** — `struct_data` has zero Flutter dependencies; `cmdr` may depend on `struct_data` but not vice versa.
- Run `dart analyze` (struct_data) and `flutter analyze` (cmdr): no new issues over the current baseline. struct_data's lints are `lints/recommended`, the root rules and `avoid_print`; `example/` opts out of `avoid_print`.

### Testing
- Unit tests go in `test/` mirroring the `lib/` structure.
- Pure logic and binary data tests use `package:test`.
- Widget tests use `package:flutter_test`.
- Name test files `*_test.dart`.

---

## Key Abstractions to Know

| Concept | Package | Location (under `lib/`) | Purpose |
|---|---|---|---|
| `VarNotifier<T>` | cmdr | `var_notifier/var_notifier.dart` | Reactive variable with notification |
| `VarKey` | cmdr | `var_notifier/var_key.dart` | Identifier for a VarNotifier in a VarCache |
| `VarCache` | cmdr | `var_notifier/var_cache.dart` | Registry/cache of VarNotifiers |
| `VarCacheController`, `VarStreamController` | cmdr | `var_notifier/var_controller.dart` | `VarCache` + `ServiceIO` sync: one-shot reads and writes; the periodic poll and push streams, restarted with backoff |
| `ServiceIO` | cmdr | `var_notifier/service_io.dart` | Abstract service input/output interface |
| `Link` | cmdr | `connection/base/link.dart` | Abstract bidirectional data link |
| `Protocol` | cmdr | `connection/base/protocol.dart` | Command/response over a `Link` and a `PacketCodec` |
| `IOField` | cmdr | `widgets/io_field/io_field.dart` | Base input/output text field widget |
| `FileStorage` | cmdr | `file_storage/file_storage.dart` | Abstract file read/write |
| `Stringifier` | cmdr | `interfaces/stringifier.dart` | `String Function(T)` typedef: a value to its display string |
| `PropertyFilter<T>` | cmdr | `interfaces/property.dart` | Mixin: a named `test` that filters an iterable (`havingProperty`) |
| `PacketCodec` | struct_data | `src/packet/packet_codec.dart` | Wire format: frame shapes, ids, checksum (a `part` of `packet.dart`; import `package:struct_data/packet.dart`) |
| `PacketTransformer` | struct_data | `src/packet/packet_parser.dart` | Stream transformer framing packets through `HeaderParser` |
| `BitStruct` | struct_data | `src/bits/bit_struct.dart` | Struct with bit-level field accessors |
| `ByteStruct` | struct_data | `src/bytes/byte_struct.dart` | Struct with byte-level field accessors |
| `TypedField` | struct_data | `src/bytes/typed_field.dart` | Native type and byte offset of a field; the base of `ByteField` and `WordField` |
| `BinaryFormat` | struct_data | `src/binary_format/binary_format.dart` | Descriptor for binary encoding of a value |
| `Serializable` | struct_data | `src/general/serializable.dart` | `StructBase` keyed by its field enum, JSON via extensions |
| `EnumMap<E,V>` | struct_data | `src/general/enum_map.dart` | Type-safe enum-keyed map |

---

## Common Pitfalls

- **Don't import Flutter in `struct_data`** — it's a pure Dart package.
- **VarNotifier disposal** — always dispose VarNotifiers when the owning widget/controller is disposed to avoid memory leaks.
- **BitStruct field order** — bit fields are packed LSB-first by default; verify bit offset calculations match your hardware specification.
- **Packet framing** — a new wire format is a `PacketCodec`, not a transformer: `HeaderParser` is the only code that sees a partial frame. A shape whose `headerOf` is an `ffi.Struct` also overrides `PacketCodec.prefixOf` with a struct sized to `prefixLength`, because `Struct.create` throws below its own length (struct_data `doc/packet_design.md`).
- **File paths** — use `path` package for cross-platform path handling in file storage implementations.
- **Primary constructors** are the house style: `class const X(final int a) extends Y`, initializers after `this :`. Run `dart fix` one `--code` at a time and read the diff.
- **pub.dev names** — pub.dev's `cmdr` is an unrelated package, and pub.dev's `struct_data` 0.1.3 differs from the local copy under the same version. cmdr's pubspec names struct_data in hosted form so it stays publishable; the workspace resolves it locally, consumers override it.
- **Commented-out code** is design intent parked mid-implementation, not dead code.

## Changing library code
- A fix goes inside the expression or loop the file already has. Needing a new construction to make it fit is the signal to look again.
- A constraint every caller already meets is an `assert`, not runtime checking. Runtime handling is for wire data and user input.
- An anomaly something downstream absorbs (the device wraps `Angle16`'s 65536 to 0) gets a one-line comment and a test pinning it, not a guard.
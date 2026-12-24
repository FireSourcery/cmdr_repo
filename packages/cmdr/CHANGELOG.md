## Unreleased

Breaking:
* `VarKey.buildViewer` takes `references` (`Object?`): what a codec needs and a const key cannot carry. `VarCache` holds them (`VarCache(references:)`, `VarCache.preallocate(keys, references:)`) and passes them to every notifier it creates or reinitializes; `VarKey.create`, `VarNotifier.ofKey`, `VarNotifier.of` and `VarNotifier.initReferences` take them, required: a family that needs none is passed `null` and ignores it. A key family narrows the type with `covariant`, so a cache built with another family's references throws at its first codec.
* `Thermistor` and `VDivider` take an `AdcConfig` (default `AdcConfig.adc5v`, the old values) in place of the mutable statics `vAdcRef` / `vInRef` / `adcMax`.
* `MotConnection` is no longer part of cmdr: a consumer builds its own over `Protocol`, `SerialLink` and `MotProtocolSocket`. `mot_connection.dart` keeps the link, the protocol and the Mot packet.
* `serial_link.dart`, `serial_link_view.dart`, `mot_connection/mot_connection.dart`, `var_notifier/var_notifier.dart`, `time_chart/time_chart.dart`, `var_widgets.dart` and `var_menu.dart` no longer re-export what they import (libserialport, `Link`, `Protocol`, struct_data, the chart and var widget files, the flyweight menu). Import the barrels (`connection.dart`, `mot_connection.dart`, `var_notifier.dart`, `widgets.dart`), or the flyweight files directly.
* `SerialLink.connect()` takes no arguments: set `portConfigName` and `baudRate` first. `baudRate` (an `int`) replaces `portConfig`, which is now built for each session.
* `Link.status` (`ValueListenable<LinkStatus>`) is a new member of `Link`. It publishes the outcome of every `connect` and `disconnect`, a lost link included. `MotConnection.status` is the serial link's, a `ValueListenable` and no longer a `ValueNotifier` it sets.
* `FlyweightMenu` binds its item buttons when it is created. `FlyweightMenuItem` is a data class, not a widget; `FlyweightMenu` holds its `FlyweightMenuSource` and builds its own `MenuItemButton`s. The `FlyweightMenuContext` lookup is gone; the first design is parked, unexported, in `flyweight_menu_v0.dart`.
* `Link.connect` returns `Future<LinkStatus>`. `SerialLink` reaches libserialport only when it opens a port, and frees a closed port one second after closing it: its reader isolate stops only by reading the closed port, within one of its 500 ms waits.
* `DriveShift` renders the gear the device reports: `actual` (a `ValueListenable<Enum?>`) replaces `initialSelect`, and `onSelect` is an `AsyncValueSetter<Enum>`, so a request shows pending until it and `confirmSelected` answer.
* `IOFieldConfig.copyWith(sliderChanged:)` is `valueChanged:`, the field it always set.
* `MenuAnchorOverlay` has no `menuController` parameter: it owns one `MenuController` across rebuilds.
* `PortDetailsView` takes a `PortDetails?` snapshot (`SerialLinkConfigController.portDetails`, taken when the port name changes); no native port is opened in `build`.
* `FileConfirmationDialogButton` is generic and takes `styleId`, `enabled` and `resultContent`.
* `FileStorageNotifier`: `confirm()` completes once (a second call throws), `processWithNotify` returns `Future<R>` and rethrows, and `dispose()` is new.
* `VarStreamController`: `beginPeriodic` and `endPeriodic` are `begin` and `end`. `pause`, `resume` and `isActive` are removed: a paused stream delivered its slice in flight on resume, a view into a reply buffer reused meanwhile. `hold` ends the streams for its action and begins them again if they ran.
* Removed, with no callers: `VarCache.allocateAll`; `ServiceStreamHandler` and its two subclasses; the parameters `updateByData(overwriteUpdateByView:)`, `VarIOField(key:)`, `VarIOField.compact(key:, controller:)`, `IOField(key:)`, `IOFieldMenu.initialValue`, `IOFieldWithSlider` (the whole class), `IOFieldConfig.copyWith(useSliderBorder:)`, `StringFormField.isReadOnly`, `Grid3.isHalfLeading`, `DriveShift.size` and `ChartController.loadWithMeta`.
* `ChartData.replaceEntries` is removed: `ChartController.replaceEntries` builds a fresh `ChartData.zero` at the controller's sizes instead of mutating the current buffer under its old caps.

Breaking (continued):
* `ChartController.useNormalizedY`, `flSpotsViewNormalized` are removed: `ChartMode` (sealed: `CaptureMode` / `FileMode`), exposed as `ChartController.mode`, owns the spot mapping, and `yMin`/`yMax` switch on it. A data load enters `FileMode`, which holds the live selection aside and serves each loaded series' last value through the entries (the legend trails the file's final numbers, not 0.0); `start` leaves the file view by re-applying the held selection — it no longer captures under the loaded names.
* `Protocol` matches a response to its request by `(id, sequence)`: each request goes out with a rolling sequence 1..255 a device may echo; an echoed sequence names its exchange exactly, and sequence 0 (control frames, a device that does not echo) falls back to the id's unsequenced slot, the most recent requester — the old behaviour. A socket drops a sequenced frame carrying another exchange's tag, so a late answer cannot complete the next request's latch. `Protocol.mapRequestResponse` takes the sequence; `trySend`'s `link.isConnected` debug assert is a runtime guard that fails the exchange at once in every build mode (a disconnect races the poll and push streams by design, so the link's state is wire state, not a caller contract).

Changed:
* `MainMenu` replaces no route when the selected destination is selected again (`MainMenuController.navigate`). A collapsed rail names each destination in a tooltip; `BottomSheetButton` takes `openTooltip` and `closeTooltip`.
* `VarStreamController` takes `restartDelay` (default 50 ms) and `maxRestartDoublings` (default 5) in place of the static `restartDelay`, and reports one error per outage: the first of either stream while the other runs clean.
* `ValueStringGetter.of` with no stringifier shows `nullString` for a null value, not `null`. `IOFieldReader` takes `valueStringGetter`.
* An idle `pollFlex` or `push` loop yields after each idle wait, so `VarStreamController.end` cancels it there. A write that must go out while the streams are ended is a direct `VarCacheController.write` or `writeAll`.
* `Protocol` disconnects its link when a read or write fails or the link's stream ends, and `Link.status` reports it.
* Dialogs take a `styleId` (`DialogButtonStyle`). `DialogButtonStyle.warning` shows the warning icon and the warning Confirm style.
* `copyWith` carries every field. `IOFieldConfig.copyWith` gains `valueNumLimits`. `VarIOFieldConfig.copyWith` forwards all of its fields into an `IOFieldConfig`, whose value getter and setter stay bound to the var.
* A polling var is polled only while it is observed (`VarNotifier.isObserved`: something listens to it) or while a `VarPollingScope` holds it. A scope skips write-only vars.
* `VarStreamController` restarts its poll and push streams independently after an error, after a backoff of 50 ms doubling to 1.6 s. A slice or `end` resets the backoff, and `begin(onError:)` gets the first error of each run of errors. A backoff timer still pending at `end` is left to expire harmlessly: it cannot resubscribe.
* `VarNotifier.applyWriteResponse(sent, status)`: an accepted write commits the sent value unless the view changed since; a rejected write reverts the view to the device value. One notification either way.
* `updateByData` does not notify when the device value is unchanged, and setting an unchanged `statusCode` does not notify.
* Mot wire format: the `MemReadRequest` payload is 8 bytes (was 12), as the firmware reads it; `MotPacketControlId.MOT_PACKET_SYNC_RESV` is retired (commented out) to match the firmware's control-frame ids.

Added:
* `VarStreamController` takes `silenceRounds` (default 3) and `begin` an `onSilence` callback: fired once when that many poll rounds in a row get no response — a device gone silent on a link that still reads connected; a response re-arms it.
* `PaginatedView` (end arrows stepping its pages, left-to-right focus order) and `FloatingPanel` (a popup moved by its header, resized from its corner), under `widgets/layouts/`, moved in from the consumer.
* `MainMenu`, `MenuContainer` and `BottomSheetButton` take a `backdrop` widget; the background image is now optional. The menu paints it behind its content; the button bar paints it over its surface and border and under its button, taps passing through. The app draws its animated borders there.
* `BleLink`, a `Link` over a UART-style GATT service (`BleUartService`: service, RX write, TX notify; `BleLink.nordicUart` the default), by `universal_ble`. TX notifications are `streamIn`, ending when the device drops the link; `send` writes in MTU - 3 chunks, one frame's chunks never interleaved with another's. `BleLinkConfigController` and `BleLinkView.device` / `.devices` scan and pick a device, as `SerialLinkView` picks a port.

Fixed:
* `MemReadRequest.build` and `MemWriteRequest.build` zero their `Resv` byte: a reused packet buffer no longer sends it stale (the device never read it; the wire bytes change).
* A chart data load shows: `ChartLegend` rebuilds its rows when the entry set changes (`ChartController.entriesListenable`, wired by `ChartLegend.of`), not on data ticks.
* Loaded chart data is viewed raw on autoscaled axes (`yMin`/`yMax` null) instead of clipped to the normalized ±1.1 window.
* `ChartController.start` after a data load begins a fresh capture at the controller's own `samplesMax`/`entriesMax` instead of appending zeros into the loaded series (since superseded: it now also restores the held live selection — see `ChartMode` above); a reselect after a load no longer sizes the capture by the file, which threw `RangeError` past the file's line count.
* `TimeChart` and `ChartStyle.gradient` cycle the palette as `legendColor` already did, so more lines than colors no longer throws `RangeError`.
* `VarStreamController.end` clears its subscriptions before awaiting their cancels, so a `begin` in that wait (a fast reconnect) starts new streams instead of leaving the app connected with none.
* `DriveShift` clears its pending state when `onSelect` throws; the error still propagates.
* `ChartData.fromMap` takes the time series from the column named `time`, not from the first column.
* `IOFieldText` clears its parse error when its `listenable` changes, so a reused field shows the new var's value.
* `VarCache.deallocate` returns false when nothing was removed.
* `IOFieldMenu` keeps its key on the menu, not on its reader, and shows its tip once.
* `DialogAnchor` follows a replaced `eventNotifier`.
* `FileStorageNotifier`: a file that fails to open or parse is not kept as the loaded file — `openWithNotify` / `openParseWithNotify` leave no file set, as a cancelled pick does, and the error continues to the caller. `HexFileStorage.openContents` starts from no segments, so a failed parse leaves none, not the previous file's.

Dependencies:
* `flutter_libserialport` moved into this package: it builds and deploys the C library `libserialport` loads. `quiver` and `flutter_form_builder` removed.
* Lints: `flutter_lints`, then the shared rules of the repository root.

## 0.0.1

* Initial version.

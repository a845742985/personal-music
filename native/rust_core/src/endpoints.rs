//! Windows COM output endpoint enumeration and change notifications (S1-04).
//!
//! [`output_snapshot`] performs a fresh enumeration of active WASAPI render
//! endpoints (`eRender` + `DEVICE_STATE_ACTIVE`, in the order returned by
//! `IMMDeviceEnumerator::EnumAudioEndpoints`) and reports the system default
//! for the console role (`GetDefaultAudioEndpoint(eRender, eConsole)`), which
//! is the endpoint cpal's default WASAPI output follows.
//!
//! Endpoint ids are `wasapi:<raw IMMDevice id>` so they are byte-for-byte the
//! `cpal::DeviceId` strings printed by `pm-audio devices` / `audio_list_devices`
//! and can be passed to `select_output_device` / `audio_play` unchanged.
//!
//! A dedicated listener thread owns the `IMMDeviceEnumerator` and the
//! `IMMNotificationClient` registration for the lifetime of the process.
//! Notification callbacks run on COM threads and do nothing but increment an
//! atomic revision counter, so they never block the audio service. Snapshot
//! enumeration is real-time on every call; an enumeration or listener failure
//! is reported in [`OutputSnapshotInfo::error`] and never panics.

use serde_json::{Value, json};

/// Prefix used by cpal WASAPI `DeviceId` strings.
pub const WASAPI_ID_PREFIX: &str = "wasapi:";

/// One active WASAPI render endpoint.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OutputEndpointInfo {
    /// cpal-compatible id: `wasapi:<raw endpoint id>`.
    pub id: String,
    /// `DEVPKEY_Device_FriendlyName`, falling back to `DEVPKEY_Device_DeviceDesc`.
    pub name: String,
    /// `DEVPKEY_DeviceInterface_FriendlyName` (adapter / interface name), or empty.
    pub adapter: String,
    /// `DEVPKEY_Device_ContainerId` as a `{xxxx...}` GUID string, or empty.
    pub container: String,
    /// True for the current console-role default output endpoint.
    pub is_default: bool,
}

impl OutputEndpointInfo {
    /// JSON shape shared with the CLI `outputs` command and `OutputSnapshotInfo`.
    pub fn to_json(&self) -> Value {
        json!({
            "id": self.id,
            "name": self.name,
            "adapter": self.adapter,
            "container": self.container,
            "is_default": self.is_default,
        })
    }
}

/// Result of one real-time output snapshot.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OutputSnapshotInfo {
    /// Active render endpoints in system enumeration order.
    pub endpoints: Vec<OutputEndpointInfo>,
    /// Id of the endpoint with `is_default == true`; `None` when there is none.
    pub default_id: Option<String>,
    /// Monotonic counter bumped by COM notification callbacks.
    pub revision: u64,
    /// Whether the COM notification listener is registered and running.
    pub listener_active: bool,
    /// Enumeration/listener error text; empty in normal operation.
    pub error: String,
}

impl OutputSnapshotInfo {
    /// Snapshot as a JSON object (`endpoints`, `default_id`, `revision`,
    /// `listener_active`, `error`).
    pub fn to_json(&self) -> Value {
        json!({
            "endpoints": self.endpoints.iter().map(OutputEndpointInfo::to_json).collect::<Vec<_>>(),
            "default_id": self.default_id,
            "revision": self.revision,
            "listener_active": self.listener_active,
            "error": self.error,
        })
    }
}

/// One endpoint as returned by the platform enumeration (raw, unnormalized).
#[derive(Debug, Clone, PartialEq, Eq)]
struct RawOutputEndpoint {
    raw_id: String,
    name: String,
    adapter: String,
    container: String,
}

/// Normalize an endpoint id to the cpal-compatible `wasapi:<raw>` form.
///
/// Already-prefixed ids (case-insensitive prefix) are not prefixed twice. An
/// empty/blank id yields an empty string.
pub fn normalize_endpoint_id(raw: &str) -> String {
    let raw = raw.trim();
    if raw.is_empty() {
        return String::new();
    }
    let prefix_len = WASAPI_ID_PREFIX.len();
    if raw
        .get(..prefix_len)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case(WASAPI_ID_PREFIX))
    {
        format!("{WASAPI_ID_PREFIX}{}", &raw[prefix_len..])
    } else {
        format!("{WASAPI_ID_PREFIX}{raw}")
    }
}

/// Format a 16-byte Windows GUID (little-endian Data1/Data2/Data3) as
/// `{xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx}`. Returns `None` for other lengths.
pub fn container_guid_string(bytes: &[u8]) -> Option<String> {
    let raw: [u8; 16] = bytes.try_into().ok()?;
    Some(guid_parts_string(
        u32::from_le_bytes([raw[0], raw[1], raw[2], raw[3]]),
        u16::from_le_bytes([raw[4], raw[5]]),
        u16::from_le_bytes([raw[6], raw[7]]),
        [
            raw[8], raw[9], raw[10], raw[11], raw[12], raw[13], raw[14], raw[15],
        ],
    ))
}

/// Format GUID fields in the canonical `StringFromGUID2` style.
fn guid_parts_string(data1: u32, data2: u16, data3: u16, data4: [u8; 8]) -> String {
    format!(
        "{{{data1:08x}-{data2:04x}-{data3:04x}-{:02x}{:02x}-{:02x}{:02x}{:02x}{:02x}{:02x}{:02x}}}",
        data4[0], data4[1], data4[2], data4[3], data4[4], data4[5], data4[6], data4[7],
    )
}

/// Combine a fresh raw enumeration with listener state into the public snapshot.
///
/// `default_id` is derived from the endpoint that got `is_default == true`, so
/// the two can never disagree: if the system default is not part of the active
/// enumeration (for example because a device change raced the enumeration), no
/// endpoint is marked default and `default_id` is `None`.
fn snapshot_from_parts(
    raw_endpoints: Vec<RawOutputEndpoint>,
    raw_default_id: Option<&str>,
    revision: u64,
    listener_active: bool,
    errors: &[String],
) -> OutputSnapshotInfo {
    let normalized_default = raw_default_id
        .map(normalize_endpoint_id)
        .filter(|id| !id.is_empty());
    let default_id = normalized_default.filter(|default_id| {
        raw_endpoints
            .iter()
            .any(|endpoint| normalize_endpoint_id(&endpoint.raw_id) == *default_id)
    });
    let endpoints = raw_endpoints
        .into_iter()
        .map(|endpoint| {
            let id = normalize_endpoint_id(&endpoint.raw_id);
            let is_default = default_id.as_deref() == Some(id.as_str());
            OutputEndpointInfo {
                id,
                name: endpoint.name,
                adapter: endpoint.adapter,
                container: endpoint.container,
                is_default,
            }
        })
        .collect();
    let error = errors
        .iter()
        .map(|text| text.trim())
        .filter(|text| !text.is_empty())
        .collect::<Vec<_>>()
        .join("; ");
    OutputSnapshotInfo {
        endpoints,
        default_id,
        revision,
        listener_active,
        error,
    }
}

/// Fresh COM snapshot of active WASAPI render endpoints plus listener state.
///
/// Never fails: enumeration or listener problems are returned in `error` while
/// any endpoint data that could be read is still returned.
#[cfg(windows)]
pub fn output_snapshot() -> OutputSnapshotInfo {
    platform::output_snapshot()
}

/// Non-Windows stub: there is no COM endpoint enumeration.
#[cfg(not(windows))]
pub fn output_snapshot() -> OutputSnapshotInfo {
    snapshot_from_parts(
        Vec::new(),
        None,
        0,
        false,
        &["Windows COM output endpoints are only available on Windows".to_string()],
    )
}

#[cfg(windows)]
mod platform {
    use std::ffi::c_void;
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
    use std::sync::mpsc::{self, Receiver, Sender, SyncSender};
    use std::sync::{Arc, Mutex, OnceLock};
    use std::thread::{self, JoinHandle};

    use windows::Win32::Devices::Properties::{
        DEVPKEY_Device_ContainerId, DEVPKEY_Device_DeviceDesc, DEVPKEY_Device_FriendlyName,
        DEVPKEY_DeviceInterface_FriendlyName,
    };
    use windows::Win32::Foundation::{PROPERTYKEY, RPC_E_CHANGED_MODE};
    use windows::Win32::Media::Audio::{
        DEVICE_STATE, DEVICE_STATE_ACTIVE, EDataFlow, ERole, IMMDevice, IMMDeviceEnumerator,
        IMMNotificationClient, IMMNotificationClient_Impl, MMDeviceEnumerator, eConsole, eRender,
    };
    use windows::Win32::System::Com::StructuredStorage::{PROPVARIANT, PropVariantClear};
    use windows::Win32::System::Com::{
        CLSCTX_ALL, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree,
        CoUninitialize, STGM_READ,
    };
    use windows::Win32::System::Variant::{VT_BLOB, VT_CLSID, VT_LPWSTR};
    use windows::Win32::UI::Shell::PropertiesSystem::IPropertyStore;
    use windows::core::{GUID, PCWSTR};

    use super::{OutputSnapshotInfo, RawOutputEndpoint, guid_parts_string, snapshot_from_parts};

    /// RAII COM apartment initialization for the calling thread.
    struct ComInit {
        uninitialize: bool,
    }

    impl ComInit {
        fn init_mta() -> Result<Self, String> {
            let hr = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) };
            if hr.is_ok() {
                Ok(Self { uninitialize: true })
            } else if hr == RPC_E_CHANGED_MODE {
                // The thread is already initialized (for example an STA); COM
                // calls still work and we must not uninitialize it.
                Ok(Self {
                    uninitialize: false,
                })
            } else {
                Err(format!("CoInitializeEx(MTA) failed: {hr:?}"))
            }
        }
    }

    impl Drop for ComInit {
        fn drop(&mut self) {
            if self.uninitialize {
                unsafe { CoUninitialize() };
            }
        }
    }

    /// RAII wrapper that always clears a `PROPVARIANT`.
    struct PropValue(PROPVARIANT);

    impl Drop for PropValue {
        fn drop(&mut self) {
            unsafe {
                let _ = PropVariantClear(&mut self.0);
            }
        }
    }

    /// Read a `VT_LPWSTR` property; `None` for missing/non-string values.
    fn property_string(store: &IPropertyStore, key: *const PROPERTYKEY) -> Option<String> {
        let value = unsafe { store.GetValue(key) }.ok()?;
        let value = PropValue(value);
        unsafe {
            let prop = &value.0.Anonymous.Anonymous;
            if prop.vt != VT_LPWSTR {
                return None;
            }
            let text = prop.Anonymous.pwszVal;
            if text.is_null() {
                return None;
            }
            text.to_string().ok()
        }
    }

    /// Read a GUID property (`VT_BLOB` containing 16 GUID bytes, or `VT_CLSID`).
    fn property_guid(store: &IPropertyStore, key: *const PROPERTYKEY) -> Option<String> {
        let value = unsafe { store.GetValue(key) }.ok()?;
        let value = PropValue(value);
        unsafe {
            let prop = &value.0.Anonymous.Anonymous;
            if prop.vt == VT_BLOB {
                let blob = &prop.Anonymous.blob;
                if blob.cbSize != 16 || blob.pBlobData.is_null() {
                    return None;
                }
                let bytes = std::slice::from_raw_parts(blob.pBlobData, 16);
                super::container_guid_string(bytes)
            } else if prop.vt == VT_CLSID {
                let guid_ptr = prop.Anonymous.puuid;
                if guid_ptr.is_null() {
                    return None;
                }
                let guid: GUID = *guid_ptr;
                Some(guid_parts_string(
                    guid.data1, guid.data2, guid.data3, guid.data4,
                ))
            } else {
                None
            }
        }
    }

    /// Raw endpoint id via `IMMDevice::GetId` (the returned PWSTR is freed).
    fn device_id(device: &IMMDevice) -> Result<String, String> {
        unsafe {
            let pwstr = device
                .GetId()
                .map_err(|err| format!("IMMDevice::GetId failed: {err}"))?;
            let converted = pwstr
                .to_string()
                .map_err(|err| format!("IMMDevice::GetId returned invalid UTF-16: {err}"));
            CoTaskMemFree(Some(pwstr.0.cast::<c_void>()));
            converted
        }
    }

    /// Friendly name, adapter (`PKEY_DeviceInterface_FriendlyName`) and
    /// container (`PKEY_Device_ContainerId`) for one endpoint.
    fn endpoint_properties(device: &IMMDevice) -> (String, String, String) {
        let store = match unsafe { device.OpenPropertyStore(STGM_READ) } {
            Ok(store) => store,
            Err(_) => return (String::new(), String::new(), String::new()),
        };
        let name = property_string(
            &store,
            &DEVPKEY_Device_FriendlyName as *const _ as *const PROPERTYKEY,
        )
        .or_else(|| {
            property_string(
                &store,
                &DEVPKEY_Device_DeviceDesc as *const _ as *const PROPERTYKEY,
            )
        })
        .unwrap_or_default();
        let adapter = property_string(
            &store,
            &DEVPKEY_DeviceInterface_FriendlyName as *const _ as *const PROPERTYKEY,
        )
        .unwrap_or_default();
        let container = property_guid(
            &store,
            &DEVPKEY_Device_ContainerId as *const _ as *const PROPERTYKEY,
        )
        .unwrap_or_default();
        (name, adapter, container)
    }

    /// Real-time enumeration of active render endpoints plus the raw default id.
    pub(super) fn enumerate_render_endpoints()
    -> Result<(Vec<RawOutputEndpoint>, Option<String>), String> {
        let _com = ComInit::init_mta()?;
        unsafe {
            let enumerator: IMMDeviceEnumerator =
                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)
                    .map_err(|err| format!("CoCreateInstance(MMDeviceEnumerator) failed: {err}"))?;
            let collection = enumerator
                .EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE)
                .map_err(|err| format!("EnumAudioEndpoints(eRender, ACTIVE) failed: {err}"))?;
            let count = collection
                .GetCount()
                .map_err(|err| format!("IMMDeviceCollection::GetCount failed: {err}"))?;
            let mut endpoints = Vec::with_capacity(count as usize);
            for index in 0..count {
                let device = collection
                    .Item(index)
                    .map_err(|err| format!("IMMDeviceCollection::Item({index}) failed: {err}"))?;
                let raw_id =
                    device_id(&device).map_err(|err| format!("endpoint {index}: {err}"))?;
                if raw_id.trim().is_empty() {
                    return Err(format!(
                        "endpoint {index}: IMMDevice::GetId returned an empty id"
                    ));
                }
                let (name, adapter, container) = endpoint_properties(&device);
                endpoints.push(RawOutputEndpoint {
                    raw_id,
                    name,
                    adapter,
                    container,
                });
            }
            // Query the default only after the active enumeration so a device
            // change between the two calls is less likely to produce a default
            // id that is absent from the returned endpoint list.
            let default_raw_id = match enumerator.GetDefaultAudioEndpoint(eRender, eConsole) {
                Ok(device) => device_id(&device).ok(),
                // E_NOTFOUND simply means there is no default render endpoint.
                Err(_) => None,
            };
            Ok((endpoints, default_raw_id))
        }
    }

    struct ListenerStatus {
        active: AtomicBool,
        error: Mutex<String>,
    }

    struct ListenerSlot {
        handle: Option<JoinHandle<()>>,
        stop: Option<Sender<()>>,
    }

    struct OutputListener {
        revision: Arc<AtomicU64>,
        status: Arc<ListenerStatus>,
        slot: Mutex<ListenerSlot>,
    }

    static LISTENER: OnceLock<OutputListener> = OnceLock::new();

    fn listener() -> &'static OutputListener {
        LISTENER.get_or_init(|| OutputListener {
            revision: Arc::new(AtomicU64::new(0)),
            status: Arc::new(ListenerStatus {
                active: AtomicBool::new(false),
                error: Mutex::new(String::new()),
            }),
            slot: Mutex::new(ListenerSlot {
                handle: None,
                stop: None,
            }),
        })
    }

    impl OutputListener {
        /// Current `(listener_active, listener_error)`.
        fn status(&self) -> (bool, String) {
            let active = self.status.active.load(Ordering::Acquire);
            let error = self
                .status
                .error
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner())
                .clone();
            (active, error)
        }

        /// Start the listener thread if needed. Returns `(active, error)`.
        ///
        /// Serialized by `slot`; a failed start is retried on the next call.
        fn ensure_started(&self) -> (bool, String) {
            let mut slot = self
                .slot
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner());
            if let Some(handle) = slot.handle.as_ref() {
                if !handle.is_finished() {
                    // Either active or still finishing; the latter is reported
                    // as inactive and restarted on the next snapshot.
                    return self.status();
                }
                let handle = slot.handle.take();
                slot.stop.take();
                if let Some(handle) = handle {
                    let _ = handle.join();
                }
            }
            *self
                .status
                .error
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()) = String::new();
            self.status.active.store(false, Ordering::Release);

            let (ready_tx, ready_rx) = mpsc::sync_channel::<Result<(), String>>(1);
            let (stop_tx, stop_rx) = mpsc::channel::<()>();
            let revision = self.revision.clone();
            let status = self.status.clone();
            let spawned = thread::Builder::new()
                .name("pm-output-listener".to_string())
                .spawn(move || listener_thread(revision, status, ready_tx, stop_rx));
            let handle = match spawned {
                Ok(handle) => handle,
                Err(err) => {
                    let message = format!("failed to spawn output listener thread: {err}");
                    *self
                        .status
                        .error
                        .lock()
                        .unwrap_or_else(|poisoned| poisoned.into_inner()) = message.clone();
                    return (false, message);
                }
            };
            slot.handle = Some(handle);
            slot.stop = Some(stop_tx);
            match ready_rx.recv() {
                Ok(Ok(())) => (true, String::new()),
                Ok(Err(err)) => {
                    if let Some(handle) = slot.handle.take() {
                        let _ = handle.join();
                    }
                    slot.stop.take();
                    (false, err)
                }
                Err(_) => {
                    let message = "output listener thread exited before registering".to_string();
                    *self
                        .status
                        .error
                        .lock()
                        .unwrap_or_else(|poisoned| poisoned.into_inner()) = message.clone();
                    if let Some(handle) = slot.handle.take() {
                        let _ = handle.join();
                    }
                    slot.stop.take();
                    (false, message)
                }
            }
        }
    }

    /// Listener thread body: owns COM init, the enumerator and the notification
    /// client until the stop signal (or process exit).
    fn listener_thread(
        revision: Arc<AtomicU64>,
        status: Arc<ListenerStatus>,
        ready: SyncSender<Result<(), String>>,
        stop: Receiver<()>,
    ) {
        let outcome = run_listener(&revision, &status, &ready, &stop);
        status.active.store(false, Ordering::Release);
        if let Err(err) = outcome {
            *status
                .error
                .lock()
                .unwrap_or_else(|poisoned| poisoned.into_inner()) = err.clone();
            let _ = ready.send(Err(err));
        }
    }

    fn run_listener(
        revision: &Arc<AtomicU64>,
        status: &ListenerStatus,
        ready: &SyncSender<Result<(), String>>,
        stop: &Receiver<()>,
    ) -> Result<(), String> {
        let _com = ComInit::init_mta()?;
        let enumerator: IMMDeviceEnumerator =
            unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }
                .map_err(|err| format!("CoCreateInstance(MMDeviceEnumerator) failed: {err}"))?;
        let client: IMMNotificationClient = EndpointNotificationClient {
            revision: revision.clone(),
        }
        .into();
        unsafe { enumerator.RegisterEndpointNotificationCallback(&client) }
            .map_err(|err| format!("RegisterEndpointNotificationCallback failed: {err}"))?;
        status.active.store(true, Ordering::Release);
        let _ = ready.send(Ok(()));

        // Park until shutdown; callbacks are delivered on COM threads and never
        // need this thread to pump messages (MTA registration).
        let _ = stop.recv();

        let unregister = unsafe { enumerator.UnregisterEndpointNotificationCallback(&client) };
        drop(client);
        drop(enumerator);
        if let Err(err) = unregister {
            return Err(format!(
                "UnregisterEndpointNotificationCallback failed: {err}"
            ));
        }
        Ok(())
    }

    /// Bumps `revision` only; no allocation, logging or blocking in callbacks.
    fn bump_revision(revision: &AtomicU64) {
        revision.fetch_add(1, Ordering::Relaxed);
    }

    #[windows::core::implement(IMMNotificationClient)]
    struct EndpointNotificationClient {
        revision: Arc<AtomicU64>,
    }

    impl IMMNotificationClient_Impl for EndpointNotificationClient_Impl {
        fn OnDeviceStateChanged(
            &self,
            _pwstrdeviceid: &PCWSTR,
            _dwnewstate: DEVICE_STATE,
        ) -> windows::core::Result<()> {
            bump_revision(&self.revision);
            Ok(())
        }

        fn OnDeviceAdded(&self, _pwstrdeviceid: &PCWSTR) -> windows::core::Result<()> {
            bump_revision(&self.revision);
            Ok(())
        }

        fn OnDeviceRemoved(&self, _pwstrdeviceid: &PCWSTR) -> windows::core::Result<()> {
            bump_revision(&self.revision);
            Ok(())
        }

        fn OnDefaultDeviceChanged(
            &self,
            flow: EDataFlow,
            role: ERole,
            _pwstrdefaultdeviceid: &PCWSTR,
        ) -> windows::core::Result<()> {
            // Only the render console-role default is reported by the snapshot.
            if flow == eRender && role == eConsole {
                bump_revision(&self.revision);
            }
            Ok(())
        }

        fn OnPropertyValueChanged(
            &self,
            _pwstrdeviceid: &PCWSTR,
            _key: &PROPERTYKEY,
        ) -> windows::core::Result<()> {
            Ok(())
        }
    }

    /// Real-time snapshot used by the public `output_snapshot`.
    pub(super) fn output_snapshot() -> OutputSnapshotInfo {
        let listener = listener();
        let (listener_active, listener_error) = listener.ensure_started();
        let revision = listener.revision.load(Ordering::Acquire);
        let mut errors: Vec<String> = Vec::new();
        if !listener_error.trim().is_empty() {
            errors.push(format!("listener: {}", listener_error.trim()));
        }
        let (raw_endpoints, raw_default_id) = match enumerate_render_endpoints() {
            Ok(parts) => parts,
            Err(err) => {
                errors.push(format!("enumeration: {}", err.trim()));
                (Vec::new(), None)
            }
        };
        snapshot_from_parts(
            raw_endpoints,
            raw_default_id.as_deref(),
            revision,
            listener_active,
            &errors,
        )
    }

    #[cfg(test)]
    mod tests {
        use super::*;
        use windows::Win32::Media::Audio;

        #[test]
        fn notification_callbacks_bump_revision_without_blocking() {
            let revision = Arc::new(AtomicU64::new(0));
            let client: IMMNotificationClient = EndpointNotificationClient {
                revision: revision.clone(),
            }
            .into();
            let null = PCWSTR::null();
            unsafe {
                client.OnDeviceAdded(null).unwrap();
                client.OnDeviceRemoved(null).unwrap();
                client
                    .OnDeviceStateChanged(null, DEVICE_STATE_ACTIVE)
                    .unwrap();
                client
                    .OnPropertyValueChanged(null, PROPERTYKEY::default())
                    .unwrap();
                // Capture-flow defaults and non-console roles do not change the
                // snapshot this module reports.
                client
                    .OnDefaultDeviceChanged(Audio::eCapture, eConsole, null)
                    .unwrap();
                client
                    .OnDefaultDeviceChanged(eRender, Audio::eMultimedia, null)
                    .unwrap();
            }
            assert_eq!(revision.load(Ordering::SeqCst), 3);
            unsafe {
                client
                    .OnDefaultDeviceChanged(eRender, eConsole, null)
                    .unwrap();
            }
            assert_eq!(revision.load(Ordering::SeqCst), 4);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn raw(raw_id: &str, name: &str) -> RawOutputEndpoint {
        RawOutputEndpoint {
            raw_id: raw_id.to_string(),
            name: name.to_string(),
            adapter: format!("{name} adapter"),
            container: "{8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c}".to_string(),
        }
    }

    #[test]
    fn endpoint_ids_are_cpal_wasapi_prefixed_and_idempotent() {
        let raw_id = "{0.0.0.00000000}.{8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c}";
        let expected = format!("wasapi:{raw_id}");
        assert_eq!(normalize_endpoint_id(raw_id), expected);
        assert_eq!(normalize_endpoint_id(&expected), expected);
        assert_eq!(normalize_endpoint_id(&format!("  {expected}  ")), expected);
        assert_eq!(normalize_endpoint_id("WASAPI:abc"), "wasapi:abc");
        assert_eq!(normalize_endpoint_id("abc"), "wasapi:abc");
        assert_eq!(normalize_endpoint_id(""), "");
        assert_eq!(normalize_endpoint_id("   "), "");
        // Non-ASCII input must not panic on byte-prefix slicing.
        assert_eq!(normalize_endpoint_id("端点"), "wasapi:端点");
    }

    #[test]
    fn container_guid_bytes_format_as_windows_guid_string() {
        let bytes = [
            0x06, 0xd2, 0x7e, 0x8c, 0x8a, 0x3f, 0x27, 0x48, 0xb3, 0xab, 0xae, 0x9e, 0x1f, 0xae,
            0xfc, 0x6c,
        ];
        assert_eq!(
            container_guid_string(&bytes).as_deref(),
            Some("{8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c}")
        );
        assert_eq!(
            container_guid_string(&[0u8; 16]).as_deref(),
            Some("{00000000-0000-0000-0000-000000000000}")
        );
        assert_eq!(container_guid_string(&bytes[..15]), None);
        assert_eq!(container_guid_string(&[]), None);
        assert_eq!(container_guid_string(&[0u8; 17]), None);
    }

    #[test]
    fn snapshot_keeps_enumeration_order_and_aligns_default() {
        let snapshot = snapshot_from_parts(
            vec![raw("a", "Speakers"), raw("b", "HDMI"), raw("c", "USB")],
            Some("b"),
            7,
            true,
            &[],
        );
        let ids: Vec<&str> = snapshot.endpoints.iter().map(|e| e.id.as_str()).collect();
        assert_eq!(ids, vec!["wasapi:a", "wasapi:b", "wasapi:c"]);
        let defaults: Vec<bool> = snapshot.endpoints.iter().map(|e| e.is_default).collect();
        assert_eq!(defaults, vec![false, true, false]);
        assert_eq!(snapshot.default_id.as_deref(), Some("wasapi:b"));
        assert_eq!(snapshot.endpoints[1].name, "HDMI");
        assert_eq!(snapshot.endpoints[1].adapter, "HDMI adapter");
        assert_eq!(
            snapshot.endpoints[1].container,
            "{8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c}"
        );
        assert!(snapshot.endpoints[1].is_default);
        assert_eq!(snapshot.revision, 7);
        assert!(snapshot.listener_active);
        assert!(snapshot.error.is_empty());
    }

    #[test]
    fn no_endpoints_is_a_clean_snapshot_without_error() {
        let snapshot = snapshot_from_parts(Vec::new(), None, 0, true, &[]);
        assert!(snapshot.endpoints.is_empty());
        assert_eq!(snapshot.default_id, None);
        assert!(snapshot.error.is_empty());
        assert!(snapshot.listener_active);
    }

    #[test]
    fn default_absent_from_enumeration_is_not_reported() {
        let snapshot = snapshot_from_parts(vec![raw("a", "Speakers")], Some("gone"), 3, true, &[]);
        assert_eq!(snapshot.default_id, None);
        assert!(!snapshot.endpoints[0].is_default);
        assert_eq!(snapshot.endpoints.len(), 1);

        let none_default = snapshot_from_parts(vec![raw("a", "Speakers")], None, 0, false, &[]);
        assert_eq!(none_default.default_id, None);
        assert!(!none_default.endpoints[0].is_default);
        assert!(!none_default.listener_active);
    }

    #[test]
    fn default_id_accepts_already_prefixed_raw_values() {
        let snapshot =
            snapshot_from_parts(vec![raw("a", "Speakers")], Some("wasapi:a"), 1, true, &[]);
        assert_eq!(snapshot.default_id.as_deref(), Some("wasapi:a"));
        assert!(snapshot.endpoints[0].is_default);
        assert_eq!(snapshot.endpoints[0].id, "wasapi:a");
    }

    #[test]
    fn error_texts_are_trimmed_joined_and_empties_skipped() {
        let snapshot = snapshot_from_parts(
            Vec::new(),
            None,
            0,
            false,
            &[
                "  enumeration: EnumAudioEndpoints failed  ".to_string(),
                "   ".to_string(),
                "listener: RegisterEndpointNotificationCallback failed".to_string(),
            ],
        );
        assert_eq!(
            snapshot.error,
            "enumeration: EnumAudioEndpoints failed; listener: RegisterEndpointNotificationCallback failed"
        );
        assert!(!snapshot.listener_active);
    }

    #[test]
    fn snapshot_json_matches_cli_and_frb_field_names() {
        let snapshot = snapshot_from_parts(vec![raw("a", "Speakers")], Some("a"), 42, true, &[]);
        assert_eq!(
            snapshot.to_json(),
            json!({
                "endpoints": [{
                    "id": "wasapi:a",
                    "name": "Speakers",
                    "adapter": "Speakers adapter",
                    "container": "{8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c}",
                    "is_default": true
                }],
                "default_id": "wasapi:a",
                "revision": 42,
                "listener_active": true,
                "error": ""
            })
        );

        let empty = snapshot_from_parts(Vec::new(), None, 0, false, &[]);
        let value = empty.to_json();
        assert_eq!(value["endpoints"], json!([]));
        assert_eq!(value["default_id"], Value::Null);
        assert_eq!(value["revision"], json!(0));
        assert_eq!(value["listener_active"], json!(false));
        assert_eq!(value["error"], json!(""));
    }
}

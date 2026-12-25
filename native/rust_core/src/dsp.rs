//! Shared 10-band peaking EQ v1 (S2-02).
//!
//! This module implements the frozen shared EQ spec consumed by both the PC
//! (Rust) and App (Kotlin) engines. The golden coefficients/outputs live in
//! `packages/pm_domain/testdata/dsp/v1/` and are checked by the tests below.
//!
//! Signal chain (see `docs/开发计划/_archive/v1.3/05-开发细则-双端共享数据协议与一致性.md` §4.9):
//! preamp linear gain `10^(dB/20)`, then ten RBJ peaking biquads in ascending
//! frequency order, each at Q = 1.414. Coefficients are computed in `f64`; the
//! per-channel/per-band filter state is `f64` and samples are returned as `f32`.
//! Bands at or above `EQ_NYQUIST_SKIP_RATIO * sample_rate`, and bands whose gain
//! is 0 dB, are skipped while processing (their coefficients are still the RBJ
//! result, or the identity for Nyquist-skipped bands). Bypass (disabled, or flat
//! with 0 dB preamp) returns input samples unchanged.

/// Number of graphic EQ bands.
pub const EQ_BAND_COUNT: usize = 10;

/// Fixed band centre frequencies in Hz (ascending).
pub const EQ_BAND_FREQUENCIES: [f64; EQ_BAND_COUNT] = [
    31.25, 62.5, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0,
];

/// Quality factor shared by every graphic band.
pub const EQ_BAND_Q: f64 = 1.414;

/// Minimum band gain in dB.
pub const EQ_MIN_BAND_GAIN_DB: f64 = -12.0;
/// Maximum band gain in dB.
pub const EQ_MAX_BAND_GAIN_DB: f64 = 12.0;
/// Band gain step in dB.
pub const EQ_GAIN_STEP_DB: f64 = 0.5;

/// Minimum preamp gain in dB.
pub const EQ_MIN_PREAMP_DB: f64 = -24.0;
/// Maximum preamp gain in dB.
pub const EQ_MAX_PREAMP_DB: f64 = 12.0;
/// Preamp gain step in dB.
pub const EQ_PREAMP_STEP_DB: f64 = 0.5;

/// A band whose centre frequency is at or above this fraction of the sample
/// rate is skipped and uses identity coefficients.
pub const EQ_NYQUIST_SKIP_RATIO: f64 = 0.49;

/// Validated shared EQ settings.
#[derive(Clone, Debug, PartialEq)]
pub struct EqSettings {
    /// Master EQ switch. When false the whole chain is bypassed.
    pub enabled: bool,
    /// Gain in dB for each band in [`EQ_BAND_FREQUENCIES`] order.
    pub band_gains: [f64; EQ_BAND_COUNT],
    /// Preamp gain in dB, applied before the band filters.
    pub preamp_db: f64,
}

impl Default for EqSettings {
    fn default() -> Self {
        Self::flat()
    }
}

/// Allows `assert_eq!(processor.settings(), settings)` even when the processor
/// getter returns an owned clone.
impl PartialEq<&EqSettings> for EqSettings {
    fn eq(&self, other: &&EqSettings) -> bool {
        self == *other
    }
}

/// Mirror of the comparison above for `&settings == processor.settings()`.
impl PartialEq<EqSettings> for &EqSettings {
    fn eq(&self, other: &EqSettings) -> bool {
        *self == other
    }
}

fn is_step_multiple(value: f64, step: f64) -> bool {
    let steps = value / step;
    (steps - steps.round()).abs() <= 1e-9
}

impl EqSettings {
    /// Validate and build settings from raw values.
    ///
    /// Band gains must be exactly ten finite values within
    /// `-12.0..=12.0` dB in steps of 0.5 dB; `preamp_db` must be finite and
    /// within `-24.0..=12.0` dB in steps of 0.5 dB.
    pub fn new(enabled: bool, band_gains: Vec<f64>, preamp_db: f64) -> Result<Self, String> {
        let count = EQ_BAND_COUNT;
        let len = band_gains.len();
        if len != count {
            return Err(format!(
                "band_gains must contain exactly {count} values (got {len})"
            ));
        }
        for (index, gain) in band_gains.iter().copied().enumerate() {
            let min = EQ_MIN_BAND_GAIN_DB;
            let max = EQ_MAX_BAND_GAIN_DB;
            let step = EQ_GAIN_STEP_DB;
            if !gain.is_finite() {
                return Err(format!(
                    "band_gains[{index}] must be a finite number (got {gain})"
                ));
            }
            if !(min..=max).contains(&gain) {
                return Err(format!(
                    "band_gains[{index}] must be within {min}..={max} dB (got {gain})"
                ));
            }
            if !is_step_multiple(gain, step) {
                return Err(format!(
                    "band_gains[{index}] must be a multiple of {step} dB (got {gain})"
                ));
            }
        }
        let min = EQ_MIN_PREAMP_DB;
        let max = EQ_MAX_PREAMP_DB;
        let step = EQ_PREAMP_STEP_DB;
        if !preamp_db.is_finite() {
            return Err(format!(
                "preamp_db must be a finite number (got {preamp_db})"
            ));
        }
        if !(min..=max).contains(&preamp_db) {
            return Err(format!(
                "preamp_db must be within {min}..={max} dB (got {preamp_db})"
            ));
        }
        if !is_step_multiple(preamp_db, step) {
            return Err(format!(
                "preamp_db must be a multiple of {step} dB (got {preamp_db})"
            ));
        }
        let mut bands = [0.0f64; EQ_BAND_COUNT];
        bands.copy_from_slice(&band_gains);
        Ok(Self {
            enabled,
            band_gains: bands,
            preamp_db,
        })
    }

    /// Flat, enabled EQ: every band at 0 dB and 0 dB preamp (bypassed).
    pub fn flat() -> Self {
        Self {
            enabled: true,
            band_gains: [0.0; EQ_BAND_COUNT],
            preamp_db: 0.0,
        }
    }

    /// True when the chain is transparent: disabled, or flat with 0 dB preamp.
    pub fn bypass(&self) -> bool {
        !self.enabled || (self.preamp_db == 0.0 && self.band_gains.iter().all(|gain| *gain == 0.0))
    }

    /// True when the EQ settings are not bypassed.
    pub fn dsp_active(&self) -> bool {
        !self.bypass()
    }
}

/// Direct-form biquad coefficients, already normalized by `a0`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct BiquadCoefficients {
    pub b0: f64,
    pub b1: f64,
    pub b2: f64,
    pub a1: f64,
    pub a2: f64,
}

impl BiquadCoefficients {
    /// Pass-through coefficients (`b0 = 1`, everything else 0).
    pub const fn identity() -> Self {
        Self {
            b0: 1.0,
            b1: 0.0,
            b2: 0.0,
            a1: 0.0,
            a2: 0.0,
        }
    }

    /// True when the coefficients are exactly the pass-through identity.
    pub fn is_identity(&self) -> bool {
        self.b0 == 1.0 && self.b1 == 0.0 && self.b2 == 0.0 && self.a1 == 0.0 && self.a2 == 0.0
    }
}

impl Default for BiquadCoefficients {
    fn default() -> Self {
        Self::identity()
    }
}

/// RBJ peaking biquad, normalized by `a0` (f64).
///
/// Invalid/non-finite inputs and a zero sample rate return the identity. The
/// Nyquist skip rule is applied by [`eq_band_coefficients`] and the processor.
pub fn peaking_coefficients(
    sample_rate: u32,
    frequency: f64,
    q: f64,
    gain_db: f64,
) -> BiquadCoefficients {
    let identity = BiquadCoefficients::identity();
    if sample_rate == 0
        || frequency <= 0.0
        || q <= 0.0
        || !frequency.is_finite()
        || !q.is_finite()
        || !gain_db.is_finite()
    {
        return identity;
    }
    let a = 10f64.powf(gain_db / 40.0);
    if !a.is_finite() || a <= 0.0 {
        return identity;
    }
    let w0 = 2.0 * std::f64::consts::PI * frequency / f64::from(sample_rate);
    let alpha = w0.sin() / (2.0 * q);
    let a0 = 1.0 + alpha / a;
    if !a0.is_finite() || a0 == 0.0 {
        return identity;
    }
    let cos_w0 = w0.cos();
    let coefficients = BiquadCoefficients {
        b0: (1.0 + alpha * a) / a0,
        b1: (-2.0 * cos_w0) / a0,
        b2: (1.0 - alpha * a) / a0,
        a1: (-2.0 * cos_w0) / a0,
        a2: (1.0 - alpha / a) / a0,
    };
    if coefficients.b0.is_finite()
        && coefficients.b1.is_finite()
        && coefficients.b2.is_finite()
        && coefficients.a1.is_finite()
        && coefficients.a2.is_finite()
    {
        coefficients
    } else {
        identity
    }
}

/// Coefficients for every graphic band in ascending frequency order.
///
/// Bands whose centre frequency is `>= 0.49 * sample_rate` keep the identity
/// coefficients (and are skipped while processing). RGB peaking coefficients
/// are still returned for 0 dB bands. A zero sample rate is an error.
pub fn eq_band_coefficients(
    settings: &EqSettings,
    sample_rate: u32,
) -> Result<[BiquadCoefficients; EQ_BAND_COUNT], String> {
    if sample_rate == 0 {
        return Err("sample_rate must be greater than 0".to_string());
    }
    let nyquist_limit = EQ_NYQUIST_SKIP_RATIO * f64::from(sample_rate);
    let mut coefficients = [BiquadCoefficients::identity(); EQ_BAND_COUNT];
    for (band, frequency) in EQ_BAND_FREQUENCIES.iter().copied().enumerate() {
        if frequency >= nyquist_limit {
            coefficients[band] = BiquadCoefficients::identity();
        } else {
            coefficients[band] =
                peaking_coefficients(sample_rate, frequency, EQ_BAND_Q, settings.band_gains[band]);
        }
    }
    Ok(coefficients)
}

/// One band's direct-form-I history for one channel.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct BiquadState {
    x1: f64,
    x2: f64,
    y1: f64,
    y2: f64,
}

/// Stateful, per-channel 10-band EQ processor.
///
/// Feed each output channel's mapped source sample through
/// [`EqProcessor::process`]. The processor keeps independent filter history
/// per channel; call [`EqProcessor::reset`] (or re-prepare / re-apply
/// settings) when seeking, switching tracks or switching presets.
#[derive(Clone, Debug)]
pub struct EqProcessor {
    settings: EqSettings,
    sample_rate: u32,
    channels: usize,
    prepared: bool,
    coefficients: [BiquadCoefficients; EQ_BAND_COUNT],
    band_active: [bool; EQ_BAND_COUNT],
    preamp_gain: f64,
    states: Vec<[BiquadState; EQ_BAND_COUNT]>,
}

impl Default for EqProcessor {
    fn default() -> Self {
        Self {
            settings: EqSettings::flat(),
            sample_rate: 0,
            channels: 0,
            prepared: false,
            coefficients: [BiquadCoefficients::identity(); EQ_BAND_COUNT],
            band_active: [false; EQ_BAND_COUNT],
            preamp_gain: 1.0,
            states: Vec::new(),
        }
    }
}

impl EqProcessor {
    /// Store new settings. Recomputes coefficients for the current sample rate
    /// (if prepared) and clears all filter history.
    pub fn set_settings(&mut self, settings: EqSettings) {
        self.settings = settings;
        self.recompute();
        self.reset();
    }

    /// Select the sample rate and channel count for processing.
    ///
    /// Recomputes coefficients for the stored settings and clears all filter
    /// history. A zero sample rate is rejected; on error the processor is left
    /// unprepared (pass-through).
    pub fn prepare(&mut self, sample_rate: u32, channels: usize) -> Result<(), String> {
        if sample_rate == 0 {
            self.sample_rate = 0;
            self.channels = 0;
            self.prepared = false;
            self.coefficients = [BiquadCoefficients::identity(); EQ_BAND_COUNT];
            self.band_active = [false; EQ_BAND_COUNT];
            self.states.clear();
            return Err("sample_rate must be greater than 0".to_string());
        }
        self.sample_rate = sample_rate;
        self.channels = channels;
        self.prepared = true;
        self.states = vec![[BiquadState::default(); EQ_BAND_COUNT]; channels];
        self.recompute();
        Ok(())
    }

    /// Clear all filter history without changing settings or format.
    pub fn reset(&mut self) {
        for channel in &mut self.states {
            channel.fill(BiquadState::default());
        }
    }

    /// Process one sample for `channel`: preamp, then active bands in ascending
    /// order. Bypass, unprepared processors, non-finite input and out-of-range
    /// channel indices never touch the filter state.
    pub fn process(&mut self, channel: usize, x: f32) -> f32 {
        if !self.prepared || channel >= self.channels || self.settings.bypass() {
            return x;
        }
        if !x.is_finite() {
            return 0.0;
        }
        let mut y = f64::from(x);
        if self.preamp_gain != 1.0 {
            y *= self.preamp_gain;
        }
        let active = self.band_active;
        let coefficients = self.coefficients;
        let Some(states) = self.states.get_mut(channel) else {
            return x;
        };
        for band in 0..EQ_BAND_COUNT {
            if !active[band] {
                continue;
            }
            let c = coefficients[band];
            let state = &mut states[band];
            let out =
                c.b0 * y + c.b1 * state.x1 + c.b2 * state.x2 - c.a1 * state.y1 - c.a2 * state.y2;
            state.x2 = state.x1;
            state.x1 = y;
            state.y2 = state.y1;
            state.y1 = out;
            y = out;
        }
        if y.is_finite() { y as f32 } else { 0.0 }
    }

    /// Current settings (clone).
    pub fn settings(&self) -> EqSettings {
        self.settings.clone()
    }

    /// True when the settings bypass the chain (mirrors [`EqSettings::bypass`]).
    pub fn bypass(&self) -> bool {
        self.settings.bypass()
    }

    /// True when the settings call for DSP (mirrors [`EqSettings::dsp_active`]).
    pub fn is_active(&self) -> bool {
        self.settings.dsp_active()
    }

    /// Alias of [`EqProcessor::is_active`] matching the settings vocabulary.
    pub fn dsp_active(&self) -> bool {
        self.settings.dsp_active()
    }

    fn recompute(&mut self) {
        self.preamp_gain = if self.settings.preamp_db.is_finite() {
            let linear = 10f64.powf(self.settings.preamp_db / 20.0);
            if linear.is_finite() { linear } else { 1.0 }
        } else {
            1.0
        };
        if !self.prepared || self.sample_rate == 0 {
            self.coefficients = [BiquadCoefficients::identity(); EQ_BAND_COUNT];
            self.band_active = [false; EQ_BAND_COUNT];
            return;
        }
        let coefficients = eq_band_coefficients(&self.settings, self.sample_rate)
            .unwrap_or_else(|_| [BiquadCoefficients::identity(); EQ_BAND_COUNT]);
        self.coefficients = coefficients;
        for band in 0..EQ_BAND_COUNT {
            self.band_active[band] =
                self.settings.band_gains[band] != 0.0 && !coefficients[band].is_identity();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    fn gains(values: [f64; EQ_BAND_COUNT]) -> Vec<f64> {
        values.to_vec()
    }

    fn single_band(rate_hz: f64) -> EqSettings {
        let mut gains = [0.0; EQ_BAND_COUNT];
        gains[5] = rate_hz;
        EqSettings::new(true, gains.to_vec(), 0.0).expect("valid single-band settings")
    }

    fn close(got: f64, expected: f64, tolerance: f64) -> bool {
        (got - expected).abs() <= tolerance
    }

    #[test]
    fn constants_match_shared_spec() {
        assert_eq!(EQ_BAND_COUNT, 10);
        assert_eq!(
            EQ_BAND_FREQUENCIES,
            [
                31.25, 62.5, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0
            ]
        );
        assert_eq!(EQ_BAND_Q, 1.414);
        assert_eq!(EQ_MIN_BAND_GAIN_DB, -12.0);
        assert_eq!(EQ_MAX_BAND_GAIN_DB, 12.0);
        assert_eq!(EQ_GAIN_STEP_DB, 0.5);
        assert_eq!(EQ_MIN_PREAMP_DB, -24.0);
        assert_eq!(EQ_MAX_PREAMP_DB, 12.0);
        assert_eq!(EQ_PREAMP_STEP_DB, 0.5);
        assert_eq!(EQ_NYQUIST_SKIP_RATIO, 0.49);
    }

    #[test]
    fn eq_settings_accepts_bounds_and_half_db_steps() {
        let low = EqSettings::new(true, gains([-12.0; EQ_BAND_COUNT]), -24.0).unwrap();
        assert_eq!(low.band_gains, [-12.0; EQ_BAND_COUNT]);
        assert_eq!(low.preamp_db, -24.0);
        let high = EqSettings::new(false, gains([12.0; EQ_BAND_COUNT]), 12.0).unwrap();
        assert_eq!(high.band_gains, [12.0; EQ_BAND_COUNT]);
        assert_eq!(high.preamp_db, 12.0);
        let mixed = EqSettings::new(
            true,
            gains([-2.5, -2.0, -1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5, 2.0]),
            2.5,
        )
        .unwrap();
        assert_eq!(mixed.band_gains[0], -2.5);
        assert_eq!(mixed.band_gains[9], 2.0);
        assert_eq!(mixed.preamp_db, 2.5);
        assert_eq!(EqSettings::flat().band_gains, [0.0; EQ_BAND_COUNT]);
    }

    #[test]
    fn eq_settings_rejects_invalid_bands_with_fixed_english_errors() {
        let err = EqSettings::new(true, vec![0.0; 9], 0.0).unwrap_err();
        assert_eq!(err, "band_gains must contain exactly 10 values (got 9)");
        let err = EqSettings::new(true, vec![0.0; 11], 0.0).unwrap_err();
        assert_eq!(err, "band_gains must contain exactly 10 values (got 11)");
        for invalid in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            let mut bands = [0.0; EQ_BAND_COUNT];
            bands[3] = invalid;
            let err = EqSettings::new(true, bands.to_vec(), 0.0).unwrap_err();
            assert_eq!(
                err,
                format!("band_gains[3] must be a finite number (got {invalid})")
            );
        }
        for invalid in [-12.5, 12.5, 13.0, -100.0, 100.0] {
            let mut bands = [0.0; EQ_BAND_COUNT];
            bands[9] = invalid;
            let err = EqSettings::new(true, bands.to_vec(), 0.0).unwrap_err();
            assert_eq!(
                err,
                format!("band_gains[9] must be within -12..=12 dB (got {invalid})")
            );
        }
        for invalid in [-11.75, -0.25, 0.25, 0.3, 1.2, 11.75] {
            let mut bands = [0.0; EQ_BAND_COUNT];
            bands[5] = invalid;
            let err = EqSettings::new(true, bands.to_vec(), 0.0).unwrap_err();
            assert_eq!(
                err,
                format!("band_gains[5] must be a multiple of 0.5 dB (got {invalid})")
            );
        }
    }

    #[test]
    fn eq_settings_rejects_invalid_preamp_with_fixed_english_errors() {
        let flat = gains([0.0; EQ_BAND_COUNT]);
        for invalid in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            let err = EqSettings::new(true, flat.clone(), invalid).unwrap_err();
            assert_eq!(
                err,
                format!("preamp_db must be a finite number (got {invalid})")
            );
        }
        for invalid in [-24.5, -25.0, 12.5, 13.0, 100.0] {
            let err = EqSettings::new(true, flat.clone(), invalid).unwrap_err();
            assert_eq!(
                err,
                format!("preamp_db must be within -24..=12 dB (got {invalid})")
            );
        }
        for invalid in [-23.75, -0.25, 0.25, 0.3, 1.2, 11.75] {
            let err = EqSettings::new(true, flat.clone(), invalid).unwrap_err();
            assert_eq!(
                err,
                format!("preamp_db must be a multiple of 0.5 dB (got {invalid})")
            );
        }
    }

    #[test]
    fn eq_settings_bypass_and_dsp_active() {
        let flat = EqSettings::flat();
        assert!(flat.enabled);
        assert_eq!(flat.band_gains, [0.0; EQ_BAND_COUNT]);
        assert_eq!(flat.preamp_db, 0.0);
        assert!(flat.bypass());
        assert!(!flat.dsp_active());

        let disabled_hot = EqSettings::new(false, gains([12.0; EQ_BAND_COUNT]), 12.0).unwrap();
        assert!(disabled_hot.bypass());
        assert!(!disabled_hot.dsp_active());

        let band_boost = EqSettings::new(
            true,
            gains([0.0, 0.0, 0.0, 0.0, 0.0, 0.5, 0.0, 0.0, 0.0, 0.0]),
            0.0,
        )
        .unwrap();
        assert!(!band_boost.bypass());
        assert!(band_boost.dsp_active());

        let band_cut = EqSettings::new(
            true,
            gains([0.0, 0.0, 0.0, 0.0, 0.0, -0.5, 0.0, 0.0, 0.0, 0.0]),
            0.0,
        )
        .unwrap();
        assert!(band_cut.dsp_active());

        let preamp_only = EqSettings::new(true, gains([0.0; EQ_BAND_COUNT]), -0.5).unwrap();
        assert!(!preamp_only.bypass());
        assert!(preamp_only.dsp_active());

        let enabled_flat_negative_zero =
            EqSettings::new(true, gains([-0.0; EQ_BAND_COUNT]), -0.0).unwrap();
        assert!(enabled_flat_negative_zero.bypass());
    }

    #[test]
    fn peaking_coefficients_follow_rbj_and_normalize_by_a0() {
        let rate = 48_000u32;
        let frequency = 1000.0;
        let q = 1.414;
        let gain_db = 6.0;
        let c = peaking_coefficients(rate, frequency, q, gain_db);
        let a = 10f64.powf(gain_db / 40.0);
        let w0 = 2.0 * std::f64::consts::PI * frequency / f64::from(rate);
        let alpha = w0.sin() / (2.0 * q);
        let a0 = 1.0 + alpha / a;
        assert!(close(c.b0, (1.0 + alpha * a) / a0, 1e-15));
        assert!(close(c.b1, (-2.0 * w0.cos()) / a0, 1e-15));
        assert!(close(c.b2, (1.0 - alpha * a) / a0, 1e-15));
        assert!(close(c.a1, (-2.0 * w0.cos()) / a0, 1e-15));
        assert!(close(c.a2, (1.0 - alpha / a) / a0, 1e-15));
        // 0 dB peaking has equal numerator/denominator taps (not the identity).
        let flat = peaking_coefficients(rate, frequency, q, 0.0);
        assert_eq!(flat.b0, 1.0);
        assert_eq!(flat.b1, flat.a1);
        assert_eq!(flat.b2, flat.a2);
        assert!(!flat.is_identity());
        // Invalid inputs degrade to the identity instead of producing NaN.
        assert_eq!(
            peaking_coefficients(0, 1000.0, q, 6.0),
            BiquadCoefficients::identity()
        );
        assert_eq!(
            peaking_coefficients(rate, f64::NAN, q, 6.0),
            BiquadCoefficients::identity()
        );
        assert_eq!(
            peaking_coefficients(rate, 1000.0, 0.0, 6.0),
            BiquadCoefficients::identity()
        );
        assert_eq!(
            peaking_coefficients(rate, 1000.0, q, f64::INFINITY),
            BiquadCoefficients::identity()
        );
        // Extreme valid gains stay finite.
        for gain in [-12.0, 12.0] {
            let c = peaking_coefficients(rate, frequency, q, gain);
            for value in [c.b0, c.b1, c.b2, c.a1, c.a2] {
                assert!(value.is_finite(), "gain {gain}: {value}");
            }
        }
    }

    #[test]
    fn eq_band_coefficients_use_nyquist_identity_guard() {
        let hot = EqSettings::new(true, gains([6.0; EQ_BAND_COUNT]), 0.0).unwrap();
        let at_32k = eq_band_coefficients(&hot, 32_000).unwrap();
        // 0.49 * 32000 = 15680 Hz: the 16 kHz band is skipped, 8 kHz is not.
        assert_eq!(at_32k[9], BiquadCoefficients::identity());
        assert!(!at_32k[8].is_identity());
        for (band, coefficient) in at_32k[..9].iter().enumerate() {
            assert!(
                !coefficient.is_identity(),
                "band {band} should be active at 32 kHz"
            );
        }
        // 0.49 * 32768 = 16056.32 Hz: 16 kHz is below the guard and processed.
        let at_32768 = eq_band_coefficients(&hot, 32_768).unwrap();
        assert!(!at_32768[9].is_identity());
        // 0.49 * 16000 = 7840 Hz: 8 kHz and 16 kHz are skipped.
        let at_16k = eq_band_coefficients(&hot, 16_000).unwrap();
        assert_eq!(at_16k[8], BiquadCoefficients::identity());
        assert_eq!(at_16k[9], BiquadCoefficients::identity());
        assert!(!at_16k[7].is_identity());
        // Zero-gain bands still report RBJ coefficients, never identity.
        let flat = EqSettings::flat();
        let flat_coeffs = eq_band_coefficients(&flat, 48_000).unwrap();
        for (band, c) in flat_coeffs.iter().enumerate() {
            assert!(
                !c.is_identity(),
                "flat band {band} must keep RBJ coefficients"
            );
            assert_eq!(c.b0, 1.0);
            assert_eq!(c.b1, c.a1);
            assert_eq!(c.b2, c.a2);
        }
        let err = eq_band_coefficients(&flat, 0).unwrap_err();
        assert_eq!(err, "sample_rate must be greater than 0");
    }

    #[test]
    fn processor_defaults_to_bypass_and_guards_channels_and_rate() {
        let mut processor = EqProcessor::default();
        assert!(processor.bypass());
        assert!(!processor.is_active());
        assert!(!processor.dsp_active());
        assert_eq!(processor.settings(), EqSettings::flat());
        assert_eq!(processor.settings(), &EqSettings::flat());
        // Unprepared processors pass samples through untouched.
        assert_eq!(processor.process(0, 0.375), 0.375);
        assert_eq!(processor.process(7, -0.5), -0.5);

        processor.prepare(48_000, 2).unwrap();
        assert_eq!(processor.process(0, 0.125), 0.125);
        assert_eq!(processor.process(1, -0.25), -0.25);

        processor.set_settings(single_band(6.0));
        assert!(processor.is_active());
        assert!(!processor.bypass());
        // Out-of-range channels are pass-through and do not panic.
        assert_eq!(processor.process(2, 0.25), 0.25);
        assert_eq!(processor.process(usize::MAX, 0.25), 0.25);
        // Invalid sample rate is rejected and disables processing.
        assert_eq!(
            processor.prepare(0, 2).unwrap_err(),
            "sample_rate must be greater than 0"
        );
        assert_eq!(processor.process(0, 0.25), 0.25);
        processor.prepare(48_000, 1).unwrap();
        assert_ne!(processor.process(0, 0.25), 0.25);
    }

    #[test]
    fn processor_applies_preamp_and_rejects_non_finite_input_without_poisoning_state() {
        // Preamp-only settings are active and scale the sample before bands.
        let mut processor = EqProcessor::default();
        processor.prepare(48_000, 1).unwrap();
        let preamp = EqSettings::new(true, gains([0.0; EQ_BAND_COUNT]), -6.0).unwrap();
        processor.set_settings(preamp.clone());
        let expected_gain = 10f64.powf(-6.0 / 20.0);
        let got = processor.process(0, 1.0) as f64;
        assert!(
            close(got, expected_gain, 1e-6),
            "got {got}, want {expected_gain}"
        );
        assert_eq!(processor.settings(), preamp);

        // A disabled chain returns the input unchanged even when otherwise hot.
        let disabled = EqSettings::new(false, gains([12.0; EQ_BAND_COUNT]), 12.0).unwrap();
        processor.set_settings(disabled);
        assert!(processor.bypass());
        assert_eq!(processor.process(0, 0.5), 0.5);

        // Non-finite input with an active chain yields 0 and leaves state clean.
        let settings = single_band(6.0);
        let mut poisoned = EqProcessor::default();
        poisoned.prepare(48_000, 1).unwrap();
        poisoned.set_settings(settings.clone());
        assert_eq!(poisoned.process(0, f32::NAN), 0.0);
        assert_eq!(poisoned.process(0, f32::INFINITY), 0.0);
        assert_eq!(poisoned.process(0, f32::NEG_INFINITY), 0.0);
        let first = poisoned.process(0, 1.0);
        assert!(first.is_finite());
        let mut fresh = EqProcessor::default();
        fresh.prepare(48_000, 1).unwrap();
        fresh.set_settings(settings);
        assert_eq!(first, fresh.process(0, 1.0));
    }

    #[test]
    fn processor_extreme_gains_stay_finite_and_bounded() {
        for rate in [44_100u32, 48_000, 96_000, 32_000, 16_000] {
            for (band_gain, preamp) in [(12.0, 12.0), (-12.0, -24.0)] {
                let settings =
                    EqSettings::new(true, gains([band_gain; EQ_BAND_COUNT]), preamp).unwrap();
                let mut processor = EqProcessor::default();
                processor.prepare(rate, 2).unwrap();
                processor.set_settings(settings);
                for i in 0..2_000 {
                    let phase = 2.0 * std::f64::consts::PI * 997.0 * f64::from(i) / f64::from(rate);
                    let x = phase.sin() as f32;
                    for channel in 0..2 {
                        let y = processor.process(channel, x);
                        assert!(y.is_finite(), "rate {rate} gain {band_gain}/{preamp}: {y}");
                        assert!(y.abs() <= 64.0, "rate {rate}: unexpectedly large {y}");
                    }
                }
            }
        }
    }

    #[test]
    fn processor_skips_zero_gain_bands_and_keeps_channels_independent() {
        let mut only_band = [0.0; EQ_BAND_COUNT];
        only_band[5] = 6.0;
        let only_band = EqSettings::new(true, only_band.to_vec(), 0.0).unwrap();
        // Adding 0 dB bands (with RBJ coefficients equal to identity only
        // mathematically) must not change the output at all.
        let mut padded = [0.0; EQ_BAND_COUNT];
        padded[5] = 6.0;
        padded[0] = 0.0;
        padded[9] = 0.0;
        let padded = EqSettings::new(true, padded.to_vec(), 0.0).unwrap();
        let mut a = EqProcessor::default();
        a.prepare(48_000, 1).unwrap();
        a.set_settings(only_band);
        let mut b = EqProcessor::default();
        b.prepare(48_000, 1).unwrap();
        b.set_settings(padded);
        for i in 0..64 {
            let x = (i as f32 / 64.0) - 0.5;
            assert_eq!(a.process(0, x), b.process(0, x));
        }

        // Independent per-channel state: feeding an impulse to channel 0 must
        // not leak into channel 1.
        let mut stereo = EqProcessor::default();
        stereo.prepare(48_000, 2).unwrap();
        stereo.set_settings(single_band(6.0));
        let left0 = stereo.process(0, 1.0);
        let right0 = stereo.process(1, 0.0);
        assert_ne!(left0, 0.0);
        assert_eq!(right0, 0.0);
        assert_ne!(stereo.process(0, 0.0), 0.0);
        assert_eq!(stereo.process(1, 0.0), 0.0);
        // A fresh channel-1 impulse behaves exactly like channel 0's first impulse.
        assert_eq!(stereo.process(1, 1.0), left0);
    }

    #[test]
    fn processor_set_settings_and_prepare_reset_history_and_recompute_coefficients() {
        let mut processor = EqProcessor::default();
        processor.prepare(48_000, 1).unwrap();
        processor.set_settings(single_band(6.0));
        let first_48k = processor.process(0, 1.0);
        let second_48k = processor.process(0, 0.0);
        assert_ne!(first_48k, 1.0);
        assert_ne!(second_48k, 0.0);
        // Re-applying the same settings resets the history, so the impulse
        // response repeats exactly.
        processor.set_settings(single_band(6.0));
        assert_eq!(processor.process(0, 1.0), first_48k);
        assert_eq!(processor.process(0, 0.0), second_48k);
        // reset() alone repeats the response for the remaining nonzero input
        // position as well (same input sample sequence from a cleared state).
        processor.reset();
        assert_eq!(processor.process(0, 1.0), first_48k);
        assert_eq!(processor.process(0, 0.0), second_48k);
        // Preparing at a new sample rate recomputes coefficients and resets.
        processor.prepare(96_000, 1).unwrap();
        let first_96k = processor.process(0, 1.0);
        assert_ne!(
            first_96k, first_48k,
            "coefficients must follow the sample rate"
        );
        // Switching to flat makes the chain transparent again.
        processor.set_settings(EqSettings::flat());
        assert!(processor.bypass());
        assert_eq!(processor.process(0, 0.25), 0.25);
    }

    fn vectors_path() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("packages")
            .join("pm_domain")
            .join("testdata")
            .join("dsp")
            .join("v1")
            .join("vectors.json")
    }

    fn parse_settings(case_id: &str, value: &serde_json::Value) -> EqSettings {
        let enabled = value["enabled"]
            .as_bool()
            .unwrap_or_else(|| panic!("{case_id}: settings.enabled must be a bool"));
        let band_gains: Vec<f64> = value["bandGains"]
            .as_array()
            .unwrap_or_else(|| panic!("{case_id}: settings.bandGains must be an array"))
            .iter()
            .map(|v| v.as_f64().expect("band gain must be a number"))
            .collect();
        let preamp_db = value["preampDb"]
            .as_f64()
            .unwrap_or_else(|| panic!("{case_id}: settings.preampDb must be a number"));
        EqSettings::new(enabled, band_gains, preamp_db)
            .unwrap_or_else(|err| panic!("{case_id}: invalid shared settings: {err}"))
    }

    fn parse_numbers(case_id: &str, field: &str, value: &serde_json::Value) -> Vec<f64> {
        value
            .as_array()
            .unwrap_or_else(|| panic!("{case_id}: {field} must be an array"))
            .iter()
            .map(|v| {
                v.as_f64()
                    .unwrap_or_else(|| panic!("{case_id}: {field} entries must be numbers"))
            })
            .collect()
    }

    fn rms(values: &[f64]) -> f64 {
        let power = values.iter().map(|v| v * v).sum::<f64>() / values.len().max(1) as f64;
        power.sqrt()
    }

    #[test]
    fn golden_vectors_v1_match_coefficients_and_outputs() {
        let path = vectors_path();
        let text = std::fs::read_to_string(&path).unwrap_or_else(|err| {
            panic!(
                "failed to read shared DSP vectors at {}: {err}",
                path.display()
            )
        });
        let vectors: serde_json::Value =
            serde_json::from_str(&text).expect("vectors.json must be valid JSON");
        assert_eq!(vectors["specVersion"].as_u64(), Some(1), "specVersion");
        let rel_tol = vectors["tolerances"]["coefficientRelative"]
            .as_f64()
            .unwrap_or(1e-6);
        let abs_tol = vectors["tolerances"]["outputAbsolute"]
            .as_f64()
            .unwrap_or(1e-4);
        assert!(
            rel_tol > 0.0 && rel_tol <= 1e-6,
            "bad coefficient tolerance {rel_tol}"
        );
        assert!(
            abs_tol > 0.0 && abs_tol <= 1e-4,
            "bad output tolerance {abs_tol}"
        );
        let cases = vectors["cases"]
            .as_array()
            .expect("vectors.json must contain a cases array");
        assert!(!cases.is_empty(), "vectors.json has no cases");
        let mut saw_single_1k_boost = false;

        for case in cases {
            let id = case["id"].as_str().expect("every vector case needs an id");
            let sample_rate = case["sampleRate"]
                .as_u64()
                .unwrap_or_else(|| panic!("{id}: sampleRate must be a number"))
                as u32;
            assert!(sample_rate > 0, "{id}: sampleRate must be positive");
            let settings = parse_settings(id, &case["settings"]);
            let expected_bypass = case["expectedBypass"]
                .as_bool()
                .unwrap_or_else(|| panic!("{id}: expectedBypass must be a bool"));
            assert_eq!(
                settings.bypass(),
                expected_bypass,
                "{id}: bypass predicate disagrees with shared vector"
            );

            let coefficients = eq_band_coefficients(&settings, sample_rate)
                .unwrap_or_else(|err| panic!("{id}: coefficients failed: {err}"));
            let expected_coefficients = case["coefficients"]
                .as_array()
                .unwrap_or_else(|| panic!("{id}: coefficients must be an array"));
            assert_eq!(
                expected_coefficients.len(),
                EQ_BAND_COUNT,
                "{id}: expected 10 bands of coefficients"
            );
            for (band, (got, expected)) in coefficients
                .iter()
                .zip(expected_coefficients.iter())
                .enumerate()
            {
                for (name, got_value, expected_value) in [
                    ("b0", got.b0, &expected["b0"]),
                    ("b1", got.b1, &expected["b1"]),
                    ("b2", got.b2, &expected["b2"]),
                    ("a1", got.a1, &expected["a1"]),
                    ("a2", got.a2, &expected["a2"]),
                ] {
                    let want = expected_value
                        .as_f64()
                        .unwrap_or_else(|| panic!("{id} band {band}: {name} must be a number"));
                    // spec.json: expected != 0 -> relative tolerance;
                    // expected == 0 -> the actual coefficient must be exactly 0.
                    if want == 0.0 {
                        assert_eq!(
                            got_value, 0.0,
                            "{id} band {band} {name}: expected exact zero, got {got_value}"
                        );
                    } else {
                        let tolerance = rel_tol * want.abs();
                        assert!(
                            close(got_value, want, tolerance),
                            "{id} band {band} {name}: got {got_value}, want {want} (tol {tolerance})"
                        );
                    }
                }
            }

            let input = parse_numbers(id, "input", &case["input"]);
            let expected = parse_numbers(id, "expected", &case["expected"]);
            assert_eq!(input.len(), expected.len(), "{id}: input/expected length");
            assert!(!input.is_empty(), "{id}: empty input");

            let mut processor = EqProcessor::default();
            processor
                .prepare(sample_rate, 1)
                .unwrap_or_else(|err| panic!("{id}: prepare failed: {err}"));
            processor.set_settings(settings.clone());
            assert_eq!(
                processor.is_active(),
                !expected_bypass,
                "{id}: processor active flag"
            );
            let mut actual = Vec::with_capacity(input.len());
            for (index, (&sample, &want)) in input.iter().zip(expected.iter()).enumerate() {
                let got = processor.process(0, sample as f32);
                actual.push(f64::from(got));
                if expected_bypass {
                    assert_eq!(
                        got, sample as f32,
                        "{id}[{index}]: bypass output must equal input at f32"
                    );
                    assert_eq!(
                        want, sample,
                        "{id}[{index}]: shared bypass expected must equal input"
                    );
                } else {
                    assert!(
                        close(f64::from(got), want, abs_tol),
                        "{id}[{index}]: got {got}, want {want} (abs tol {abs_tol})"
                    );
                }
            }

            if id == "single_1k_boost_manual_48000" {
                saw_single_1k_boost = true;
                let input_rms = rms(&input);
                let output_rms = rms(&expected);
                let actual_rms = rms(&actual);
                assert!(input_rms > 0.0, "{id}: input must have measurable energy");
                assert!(
                    output_rms > input_rms * 1.2,
                    "{id}: 1 kHz boost must be clearly measurable in the shared vector (in {input_rms}, out {output_rms})"
                );
                assert!(
                    actual_rms > input_rms * 1.2,
                    "{id}: 1 kHz boost must be clearly measurable in the Rust output (in {input_rms}, out {actual_rms})"
                );
            }
        }

        assert!(
            saw_single_1k_boost,
            "vectors.json must contain the single_1k_boost_manual_48000 case"
        );
    }
}

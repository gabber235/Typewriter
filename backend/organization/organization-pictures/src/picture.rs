//! Reads the picture somebody uploaded and writes it anew.
//!
//! The file comes from a stranger. Its weight and its size are checked before a pixel is read, the
//! decoder may hold only so much, and only pixels go on to the new files, so nothing else of the
//! original is left.

use std::io::Cursor;

use image_webp::{ColorType, EncoderParams, EncodingError, WebPEncoder};
use png::{BitDepth, Decoder, Limits, Transformations};

/// The most a file may weigh.
const LARGEST_FILE: usize = 1_000_000;
/// How many pixels a picture is wide and high.
pub const SIDE: u32 = 512;
/// The same of the smaller one that is stored too.
pub const SMALL_SIDE: u32 = SIDE / 2;
/// What the decoder may hold: the pixels at 16 bits a channel, with room to read them.
const DECODER_BYTES: usize = 8 * 1024 * 1024;
/// High enough that nobody sees a difference in a logo.
const QUALITY: u8 = 90;

/// The two files that are stored.
pub struct Written {
    pub large: Vec<u8>,
    pub small: Vec<u8>,
}

/// Writes the picture in `file` anew, or gives none when it is not a square PNG of [`SIDE`] pixels.
pub fn write_anew(file: &[u8]) -> Result<Option<Written>, EncodingError> {
    let Some(pixels) = read(file) else {
        return Ok(None);
    };
    Ok(Some(Written {
        large: encode(&pixels, SIDE)?,
        small: encode(&halved(&pixels), SMALL_SIDE)?,
    }))
}

/// The red, green, blue and alpha of each pixel.
fn read(file: &[u8]) -> Option<Vec<[u8; 4]>> {
    if file.len() > LARGEST_FILE {
        return None;
    }
    let mut decoder = Decoder::new_with_limits(
        Cursor::new(file),
        Limits {
            bytes: DECODER_BYTES,
        },
    );
    // Compressed chunks that are no pixels are skipped instead of unpacked.
    decoder.set_ignore_text_chunk(true);
    decoder.set_ignore_iccp_chunk(true);
    decoder.set_transformations(Transformations::normalize_to_color8() | Transformations::ALPHA);
    let header = decoder.read_header_info().ok()?;
    if (header.width, header.height) != (SIDE, SIDE) {
        return None;
    }

    let mut reader = decoder.read_info().ok()?;
    let mut bytes = vec![0; reader.output_buffer_size()?];
    let frame = reader.next_frame(&mut bytes).ok()?;
    if (frame.width, frame.height, frame.bit_depth) != (SIDE, SIDE, BitDepth::Eight) {
        return None;
    }
    let bytes = &bytes[..frame.buffer_size()];
    let pixels: Vec<[u8; 4]> = match frame.color_type {
        png::ColorType::Rgba => bytes.as_chunks().0.to_vec(),
        png::ColorType::GrayscaleAlpha => bytes
            .as_chunks()
            .0
            .iter()
            .map(|&[gray, alpha]| [gray, gray, gray, alpha])
            .collect(),
        _ => return None,
    };
    (pixels.len() == (SIDE * SIDE) as usize).then_some(pixels)
}

/// The picture at half its side. A pixel counts as much as it is there, so what is see through
/// leaves no edge around the rest.
fn halved(pixels: &[[u8; 4]]) -> Vec<[u8; 4]> {
    let side = SIDE as usize;
    let mixed = |row: usize, column: usize| {
        let at = row * 2 * side + column * 2;
        let four = [at, at + 1, at + side, at + side + 1].map(|at| pixels[at].map(u32::from));
        let alpha: u32 = four.iter().map(|pixel| pixel[3]).sum();
        let channel = |channel: usize| {
            let sum: u32 = four.iter().map(|pixel| pixel[channel] * pixel[3]).sum();
            rounded(sum, alpha)
        };
        [channel(0), channel(1), channel(2), rounded(alpha, 4)]
    };
    (0..side / 2)
        .flat_map(|row| (0..side / 2).map(move |column| (row, column)))
        .map(|(row, column)| mixed(row, column))
        .collect()
}

/// `sum` shared by `parts`, to the nearest whole number, or 0 when there are none.
fn rounded(sum: u32, parts: u32) -> u8 {
    (sum + parts / 2)
        .checked_div(parts)
        .map_or(0, |share| u8::try_from(share).unwrap_or(u8::MAX))
}

/// The smaller of an exact and an almost exact WebP. Drawn logos are smallest exact, photos are not.
fn encode(pixels: &[[u8; 4]], side: u32) -> Result<Vec<u8>, EncodingError> {
    let opaque = pixels.iter().all(|pixel| pixel[3] == u8::MAX);
    let (bytes, color) = if opaque {
        let colors = pixels.iter().flat_map(|&[r, g, b, _]| [r, g, b]).collect();
        (colors, ColorType::Rgb8)
    } else {
        (pixels.concat(), ColorType::Rgba8)
    };
    let write = |use_lossy| {
        let mut params = EncoderParams::default();
        params.use_lossy = use_lossy;
        params.lossy_quality = QUALITY;
        let mut file = Vec::new();
        let mut encoder = WebPEncoder::new(&mut file);
        encoder.set_params(params);
        encoder.encode(&bytes, side, side, color)?;
        Ok::<_, EncodingError>(file)
    };
    let (exact, almost) = (write(false)?, write(true)?);
    Ok(if exact.len() <= almost.len() {
        exact
    } else {
        almost
    })
}

#[cfg(test)]
mod tests;

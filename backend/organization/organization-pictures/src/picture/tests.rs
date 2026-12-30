use std::io::Cursor;

use image_webp::WebPDecoder;
use png::{BitDepth, ColorType, Encoder};

use super::*;

/// A PNG of `side` pixels whose pixel at (row, column) is `pixel`.
fn png_of(side: u32, pixel: impl Fn(u32, u32) -> [u8; 4]) -> Vec<u8> {
    png_with(side, side, pixel, |_| {})
}

fn png_with(
    width: u32,
    height: u32,
    pixel: impl Fn(u32, u32) -> [u8; 4],
    more: impl Fn(&mut Encoder<'_, &mut Vec<u8>>),
) -> Vec<u8> {
    let mut file = Vec::new();
    let mut encoder = Encoder::new(&mut file, width, height);
    encoder.set_color(ColorType::Rgba);
    encoder.set_depth(BitDepth::Eight);
    more(&mut encoder);
    let pixels: Vec<u8> = (0..height)
        .flat_map(|row| (0..width).map(move |column| (row, column)))
        .flat_map(|(row, column)| pixel(row, column))
        .collect();
    let mut writer = encoder.write_header().unwrap();
    writer.write_image_data(&pixels).unwrap();
    writer.finish().unwrap();
    file
}

/// The side of the WebP `file` and its pixels as they are shown.
fn shown(file: &[u8]) -> (u32, Vec<[u8; 4]>) {
    let mut decoder = WebPDecoder::new(Cursor::new(file)).unwrap();
    let (width, height) = decoder.dimensions();
    assert_eq!(width, height);
    let mut bytes = vec![0; decoder.output_buffer_size().unwrap()];
    decoder.read_image(&mut bytes).unwrap();
    let pixels = if decoder.has_alpha() {
        bytes.as_chunks().0.to_vec()
    } else {
        let colors = bytes.as_chunks().0;
        colors.iter().map(|&[r, g, b]| [r, g, b, 255]).collect()
    };
    (width, pixels)
}

fn accepted(file: &[u8]) -> bool {
    write_anew(file).unwrap().is_some()
}

/// Colors that change softly with some grain, as in a photo.
fn photo(row: u32, column: u32) -> [u8; 4] {
    let grain = (row.wrapping_mul(7919) ^ column.wrapping_mul(104_729)) % 13;
    let tone = |at: u32| u8::try_from(at / 3 + grain).unwrap();
    [tone(row), tone(column), tone((row + column) / 2), 255]
}

#[test]
fn a_drawn_logo_comes_out_exactly_at_both_sizes() {
    let color = |row: u32, column: u32, side: u32| {
        if row < side / 2 && column < side / 2 {
            [200, 30, 40, 255]
        } else {
            [250, 240, 230, 255]
        }
    };
    let written = write_anew(&png_of(SIDE, |row, column| color(row, column, SIDE)))
        .unwrap()
        .unwrap();

    for (file, side) in [(&written.large, SIDE), (&written.small, SMALL_SIDE)] {
        let (shown_side, pixels) = shown(file);
        assert_eq!(shown_side, side);
        for (at, pixel) in pixels.iter().enumerate() {
            let at = u32::try_from(at).unwrap();
            assert_eq!(*pixel, color(at / side, at % side, side));
        }
    }
}

#[test]
fn a_photo_becomes_much_smaller_and_looks_the_same() {
    let file = png_of(SIDE, photo);
    let written = write_anew(&file).unwrap().unwrap();

    assert!(
        written.large.len() * 4 < file.len(),
        "{} bytes became {}",
        file.len(),
        written.large.len()
    );
    let (_, pixels) = shown(&written.large);
    let off: u64 = pixels
        .iter()
        .enumerate()
        .map(|(at, pixel)| {
            let at = u32::try_from(at).unwrap();
            let meant = photo(at / SIDE, at % SIDE);
            (0..3)
                .map(|channel| u64::from(pixel[channel].abs_diff(meant[channel])))
                .sum::<u64>()
        })
        .sum();
    let average = off / (pixels.len() as u64 * 3);
    assert!(average <= 4, "a channel is {average} off on average");
}

#[test]
fn what_is_see_through_leaves_no_edge_in_the_smaller_one() {
    // Every other column is see through, and would be black if it counted.
    let file = png_of(SIDE, |_, column| {
        if column % 2 == 0 {
            [240, 120, 60, 255]
        } else {
            [0, 0, 0, 0]
        }
    });
    let (_, pixels) = shown(&write_anew(&file).unwrap().unwrap().small);
    assert!(pixels.iter().all(|pixel| *pixel == [240, 120, 60, 128]));
}

#[test]
fn nothing_but_the_pixels_is_left_of_the_file() {
    let secret = "taken at home";
    let file = png_with(
        SIDE,
        SIDE,
        |_, _| [9, 9, 9, 255],
        |encoder| {
            encoder
                .add_text_chunk("Comment".to_owned(), secret.to_owned())
                .unwrap();
        },
    );
    let holds = |bytes: &[u8]| {
        bytes
            .windows(secret.len())
            .any(|part| part == secret.as_bytes())
    };
    assert!(holds(&file));

    let written = write_anew(&file).unwrap().unwrap();
    assert!(!holds(&written.large) && !holds(&written.small));
}

#[test]
fn only_a_whole_square_of_the_right_size_is_taken() {
    let gray = |_, _| [128, 128, 128, 255];
    let good = png_of(SIDE, gray);
    assert!(accepted(&good));

    assert!(!accepted(&png_of(SIDE / 2, gray)), "too small");
    assert!(!accepted(&png_of(SIDE * 2, gray)), "too large");
    assert!(
        !accepted(&png_with(SIDE, SIDE / 2, gray, |_| {})),
        "not square"
    );
    assert!(!accepted(&good[..good.len() / 2]), "cut off");
    assert!(!accepted(b"<svg onload='alert(1)'/>"), "no PNG at all");
    assert!(!accepted(&[]), "empty");
}

#[test]
fn a_file_over_the_limit_is_refused_however_good_it_is() {
    let mut file = png_of(SIDE, |_, _| [1, 2, 3, 255]);
    assert!(accepted(&file));
    file.resize(LARGEST_FILE + 1, 0);
    assert!(!accepted(&file));
}

#[test]
fn a_file_that_lies_about_its_size_is_refused_before_it_is_unpacked() {
    let mut file = png_of(SIDE, |_, _| [1, 2, 3, 255]);
    // The width and height in the header, with the checksum that belongs to them.
    let huge = 0x7fff_ffff_u32.to_be_bytes();
    file[16..20].copy_from_slice(&huge);
    file[20..24].copy_from_slice(&huge);
    let checksum = crc32(&file[12..29]);
    file[29..33].copy_from_slice(&checksum.to_be_bytes());
    let header = Decoder::new(Cursor::new(&file))
        .read_header_info()
        .map(|it| it.width);
    assert_eq!(header.ok(), Some(0x7fff_ffff), "the header itself is fine");

    assert!(!accepted(&file));
}

/// The checksum of a PNG chunk.
fn crc32(bytes: &[u8]) -> u32 {
    !bytes.iter().fold(u32::MAX, |crc, byte| {
        (0..8).fold(crc ^ u32::from(*byte), |crc, _| {
            (crc >> 1) ^ (0xEDB8_8320 * (crc & 1))
        })
    })
}

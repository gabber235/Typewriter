//! Sets of source lines, small and quick enough to compare every unit with every other one.

use std::collections::HashMap;

/// Gives each source line a number, so a set of lines is a set of bits.
#[derive(Default)]
pub struct Numbering {
    numbers: HashMap<(String, u32), usize>,
}

impl Numbering {
    pub fn number(&mut self, source: &str, line: u32) -> usize {
        let next = self.numbers.len();
        *self
            .numbers
            .entry((source.to_owned(), line))
            .or_insert(next)
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct LineSet(Vec<u64>);

impl LineSet {
    pub fn insert(&mut self, line: usize) {
        let word = line / 64;
        if self.0.len() <= word {
            self.0.resize(word + 1, 0);
        }
        self.0[word] |= 1 << (line % 64);
    }

    pub fn add(&mut self, other: &Self) {
        if self.0.len() < other.0.len() {
            self.0.resize(other.0.len(), 0);
        }
        for (mine, theirs) in self.0.iter_mut().zip(&other.0) {
            *mine |= theirs;
        }
    }

    /// How many lines of this set `other` does not hold.
    pub fn beyond(&self, other: &Self) -> usize {
        self.0
            .iter()
            .enumerate()
            .map(|(index, word)| {
                (word & !other.0.get(index).copied().unwrap_or(0)).count_ones() as usize
            })
            .sum()
    }
}

impl FromIterator<usize> for LineSet {
    fn from_iter<I: IntoIterator<Item = usize>>(lines: I) -> Self {
        let mut set = Self::default();
        for line in lines {
            set.insert(line);
        }
        set
    }
}

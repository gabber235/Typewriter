//! Where a suite is, said in words written here only. The night can tell in public where the full
//! deployment stopped this way, while everything else that run prints stays private.

/// What a suite does at a moment, in order.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Stage {
    Build,
    Infrastructure,
    Cluster,
    Release,
    Stack,
    Scenarios,
}

const MARK: &str = "suite stage: ";

impl Stage {
    const ALL: [Self; 6] = [
        Self::Build,
        Self::Infrastructure,
        Self::Cluster,
        Self::Release,
        Self::Stack,
        Self::Scenarios,
    ];

    /// Reads on after "it stopped while".
    pub fn says(self) -> &'static str {
        match self {
            Self::Build => "building the backend",
            Self::Infrastructure => "fetching the Infrastructure repository",
            Self::Cluster => "starting the cluster",
            Self::Release => "releasing the backend to the cluster",
            Self::Stack => "building and starting the stack",
            Self::Scenarios => "running the scenarios",
        }
    }

    /// Marks in the suite's output that it starts this stage.
    pub fn begin(self) {
        println!("{MARK}{}", self.says());
    }

    /// The last stage `output` marks.
    pub fn last_in(output: &str) -> Option<Self> {
        output
            .lines()
            .rev()
            .filter_map(|line| line.strip_prefix(MARK))
            .find_map(|says| Self::ALL.into_iter().find(|stage| stage.says() == says))
    }

    /// The stage a sentence made with [`Self::says`] names.
    pub fn named_in(sentence: &str) -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|stage| sentence.contains(stage.says()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_stage_known_here_is_read_from_the_output() {
        let output = format!(
            "{MARK}{}\ntoken abc\n{MARK}{}\nerror: token abc\n{MARK}token abc\n",
            Stage::Build.says(),
            Stage::Cluster.says(),
        );
        assert_eq!(Stage::last_in(&output), Some(Stage::Cluster));
        assert_eq!(Stage::last_in("error: token abc"), None);
    }

    #[test]
    fn a_sentence_names_the_stage_it_was_made_with() {
        for stage in Stage::ALL {
            let sentence = format!("it stopped while {}, and", stage.says());
            assert_eq!(Stage::named_in(&sentence), Some(stage));
        }
    }
}

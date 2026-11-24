use serde::{Deserialize, Serialize};

/// Structured step recorded during symbolic or numeric CAS evaluation.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct CasStep {
    pub title: String,
    pub latex: String,
    pub explanation: String,
}

/// Accumulates human-readable calculation steps for expandable step-by-step display.
#[derive(Debug, Clone, Default)]
pub struct StepRecorder {
    steps: Vec<CasStep>,
}

impl StepRecorder {
    pub fn new() -> Self {
        Self { steps: Vec::new() }
    }

    pub fn push(
        &mut self,
        title: impl Into<String>,
        latex: impl Into<String>,
        explanation: impl Into<String>,
    ) {
        self.steps.push(CasStep {
            title: title.into(),
            latex: latex.into(),
            explanation: explanation.into(),
        });
    }

    pub fn is_empty(&self) -> bool {
        self.steps.is_empty()
    }

    pub fn into_steps(self) -> Vec<CasStep> {
        self.steps
    }

    pub fn steps(&self) -> &[CasStep] {
        &self.steps
    }
}

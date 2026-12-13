//! The Python projection (#390 stage 4): the same crate as a pyo3
//! extension module. The wire is JSON text, mirroring the WASM lane.

#[cfg(feature = "python")]
mod imp {
    use pyo3::exceptions::PyValueError;
    use pyo3::prelude::*;

    /// A sealed artifact loaded once; parse from any entry.
    #[pyclass]
    struct Ceradoc {
        artifact: String,
    }

    #[pymethods]
    impl Ceradoc {
        /// Load a sealed artifact's JSON text (the original sealed
        /// bytes — the engine verifies the byte checksum).
        #[new]
        fn new(artifact_json: String) -> Self {
            Self { artifact: artifact_json }
        }

        /// Parse + inflate through the embedded model-bindings table;
        /// returns the inflated tree as JSON text.
        fn parse(&self, entry: &str, input: &str) -> PyResult<String> {
            let value = crate::parse(&self.artifact, entry, input)
                .map_err(PyValueError::new_err)?;
            serde_json::to_string(&value).map_err(|e| PyValueError::new_err(e.to_string()))
        }

        /// The raw capture tree as JSON text.
        fn parse_shape(&self, entry: &str, input: &str) -> PyResult<String> {
            let value = crate::parse_shape(&self.artifact, entry, input)
                .map_err(PyValueError::new_err)?;
            serde_json::to_string(&value).map_err(|e| PyValueError::new_err(e.to_string()))
        }
    }

    #[pymodule]
    fn ceradoc_rs(m: &Bound<'_, PyModule>) -> PyResult<()> {
        m.add_class::<Ceradoc>()?;
        Ok(())
    }
}

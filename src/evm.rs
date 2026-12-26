use anyhow::Result;

#[derive(Debug)]
pub struct EvmResult {
    pub success: bool,
    pub output: Vec<u8>,
}

pub trait EvmExecutor {
    fn execute(
        &mut self,
        bytecode: Vec<u8>,
        calldata: Vec<u8>,
        gas_limit: u64,
        companion: Option<Vec<u8>>,
        capture_output: bool,
    ) -> Result<EvmResult>;
}

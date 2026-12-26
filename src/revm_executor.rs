use anyhow::Result;
use revm::{
    context::{Context, TxEnv},
    database::CacheDB,
    database_interface::EmptyDB,
    primitives::{Address, U256, Bytes, TxKind, keccak256, KECCAK_EMPTY},
    bytecode::Bytecode,
    state::AccountInfo,
    ExecuteEvm, MainBuilder, MainContext,
};
use std::str::FromStr;
use crate::evm::{EvmResult, EvmExecutor};

pub struct RevmExecutor {
    contract_address: Address,
    caller_address: Address,
}

impl RevmExecutor {
    pub fn new() -> Result<Self> {
        let contract_address = Address::from_str("0x0000000000000000000000000000000000000042")?;
        let caller_address = Address::from_str("0x0000000000000000000000000000000000000001")?;

        Ok(Self {
            contract_address,
            caller_address,
        })
    }
}

impl EvmExecutor for RevmExecutor {
    fn execute(
        &mut self,
        bytecode: Vec<u8>,
        calldata: Vec<u8>,
        gas_limit: u64,
        companion: Option<Vec<u8>>,
        capture_output: bool,
    ) -> Result<EvmResult> {
        // Create a fresh database for each execution
        let mut cache_db = CacheDB::<EmptyDB>::default();
        // Block one has a zero parent hash in this synthetic environment.
        cache_db.cache.block_hashes.insert(Default::default(), Default::default());

        // Insert the contract code into the database as deployed code
        let bytecode_hash = keccak256(&bytecode);
        cache_db.insert_account_info(
            self.contract_address,
            AccountInfo {
                balance: U256::ZERO,
                nonce: 0,
                code_hash: bytecode_hash,
                code: Some(Bytecode::new_raw(Bytes::from(bytecode))),
            },
        );

        if let Some(code) = companion {
            cache_db.insert_account_info(
                Address::from_str("0x0000000000000000000000000000000000000043")?,
                AccountInfo {
                    balance: U256::ZERO,
                    nonce: 0,
                    code_hash: keccak256(&code),
                    code: Some(Bytecode::new_raw(Bytes::from(code))),
                },
            );
        }

        // Also fund the caller account
        cache_db.insert_account_info(
            self.caller_address,
            AccountInfo {
                balance: U256::from(100_000_000_000_000_000_000u128), // 100 ETH
                nonce: 0,
                code_hash: KECCAK_EMPTY,
                code: None,
            },
        );

        // Build transaction
        let tx = TxEnv::builder()
            .caller(self.caller_address)
            .kind(TxKind::Call(self.contract_address))
            .data(Bytes::from(calldata))
            .gas_limit(gas_limit)
            .gas_price(1_000_000_000u128) // 1 gwei
            .build()
            .map_err(|e| anyhow::anyhow!("Invalid transaction: {e:?}"))?;

        // Build context and EVM
        let ctx = Context::mainnet()
            .modify_cfg_chained(|cfg| {
                cfg.spec = revm::primitives::hardfork::SpecId::CANCUN;
                cfg.chain_id = 1;
            })
            .modify_block_chained(|block| {
                block.number = U256::from(1);
                block.timestamp = U256::from(1);
                block.gas_limit = gas_limit.max(30_000_000);
                block.basefee = 1_000_000_000;
                block.prevrandao = Some(Default::default());
            })
            .with_db(cache_db);

        let mut evm = ctx.build_mainnet();
        let result = evm.transact(tx)
            .map_err(|e| anyhow::anyhow!("EVM execution error: {e:?}"))?
            .result;
        Ok(EvmResult {
            success: result.is_success(),
            output: if capture_output {
                result.output().map(|bytes| bytes.to_vec()).unwrap_or_default()
            } else {
                Vec::new()
            },
        })
    }
}

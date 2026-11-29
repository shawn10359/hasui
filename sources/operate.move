/// Interface for operator.
module haedal::operate {
    use sui::tx_context::{TxContext};
    use sui_system::sui_system::{SuiSystemState};

    use haedal::manage::{OperatorCap};
    use haedal::staking::{Self, Staking};

    public entry fun toggle_stake(_: &OperatorCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_stake(staking, status);
    }

    public entry fun toggle_unstake(_: &OperatorCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_unstake(staking, status);
    }

    public entry fun toggle_claim(_: &OperatorCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_claim(staking, status);
    }

    /// Call `do_stake` at the end of every epoch.
    /// It updates the exchange rate of haSUI/SUI.
    public entry fun do_stake(
        _: &OperatorCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::do_stake(staking, wrapper, validators, ctx);
    }

    /// Call `update_total_rewards_onchain` at the begining of every epoch.
    /// It updates the exchange rate of haSUI/SUI.
    public entry fun update_total_rewards_onchain(_: &OperatorCap, staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::update_total_rewards_onchain(staking, wrapper, ctx);
    }

    /// Call `unstake_inactive_validators` after `update_total_rewards_onchain`.
    public entry fun unstake_inactive_validators(_: &OperatorCap, staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::unstake_inactive_validators(staking, wrapper, ctx);
    }

    /// Call `do_unstake_onchain` at the begining of every epoch.
    /// It unstakes StakedSuis to approve the claim SUIs.
    public entry fun do_unstake_onchain(
        _: &OperatorCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::do_unstake_onchain_by_validator(staking, wrapper, validators, ctx);
    }

    /// Call `unstake_pools` to unstake all the StakedSuis when the validators are risky.
    public entry fun unstake_pools(
        _: &OperatorCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::unstake_validator_pools(staking, wrapper, validators, ctx);
    }

    /// At the begining of every epoch, do below:
    /// 1. pause claim/stake/unstake
    /// 2. call `update_validator_rewards` for every validator separately(to avoid abort for update all the validators at a time like update_total_rewards_onchain)
    /// 3. resume claim/stake/unstake
    public entry fun update_validator_rewards(_: &OperatorCap, staking: &mut Staking, wrapper: &mut SuiSystemState, validator: address, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::update_validator_rewards(staking, wrapper, validator, ctx);
    }

    /// Call `unstake_from_validator` to unstake some StakedSuis when the validators have many StakedSuis.
    /// If a validators have many StakedSuis, it has the risk of failing `update_validator_rewards`.
    public entry fun unstake_from_validator(
        _: &OperatorCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validator: address,
        amount: u64,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::unstake_from_validator(staking, wrapper, validator, amount, ctx);
    }

    public entry fun sort_validators(_: &OperatorCap, staking: &mut Staking, validators: vector<address>) {
        staking::assert_version(staking);
        staking::sort_validators(staking, validators);
    }
}

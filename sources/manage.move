/// Interface for admin.
module haedal::manage {

    use sui::transfer;
    use sui::coin::{TreasuryCap};
    use sui::object::{Self, UID};
    use sui::tx_context::{Self, TxContext};
    //use sui::balance::{Self};

    use sui_system::sui_system::{SuiSystemState};

    use haedal::hasui::{HASUI};
    use haedal::staking::{Self, Staking};
    use haedal::config::{Self};


    const EInitialized: u64 = 1;

    /// `AdminCap` is used by an administrator.
    struct AdminCap has store, key {
        id: UID,
        init: bool,
    }

    struct MinorSignCap has store, key {
        id: UID,
    }

    struct BreakerCap has store, key {
        id: UID,
    }

    struct RobotCap has store, key {
        id: UID,
    }

    /// `OperatorCap` is used by the offchain programs.
    struct OperatorCap has store, key {
        id: UID,
    }

    fun init(ctx: &mut TxContext) {
        let sender = tx_context::sender(ctx);

        transfer::transfer<AdminCap>(AdminCap {
            id: object::new(ctx),
            init: false,
        }, sender);

        transfer::transfer<OperatorCap>(OperatorCap {
            id: object::new(ctx),
        }, sender);
    }

    #[test_only]
    public fun init_staking_for_test(ctx: &mut TxContext) {
        init(ctx);
    }

    public entry fun set_minor_sign_cap_to_address(_: &AdminCap, account: address, ctx: &mut TxContext) {
        transfer::transfer<MinorSignCap>(MinorSignCap {
            id: object::new(ctx),
        }, account);
    }

    public entry fun set_breaker_cap_to_address(_: &AdminCap, account: address, ctx: &mut TxContext) {
        transfer::transfer<BreakerCap>(BreakerCap {
            id: object::new(ctx),
        }, account);
    }
    
    public entry fun set_robot_cap_to_address(_: &AdminCap, account: address, ctx: &mut TxContext) {
        transfer::transfer<RobotCap>(RobotCap {
            id: object::new(ctx),
        }, account);
    }

    /// for admins
    public entry fun initialize(cap: &mut AdminCap, treasuryCap: TreasuryCap<HASUI>, ctx: &mut TxContext) {
        assert!(!cap.init, EInitialized);

        staking::initialize(treasuryCap, ctx);
        cap.init = true;
    }

    public entry fun set_deposit_fee(_: &AdminCap, staking: &mut Staking, deposit_fee: u64) {
        staking::assert_version(staking);
        config::set_deposit_fee(staking::get_config_mut(staking), deposit_fee);
    }

    public entry fun set_reward_fee(_: &AdminCap, staking: &mut Staking, reward_fee: u64) {
        staking::assert_version(staking);
        config::set_reward_fee(staking::get_config_mut(staking), reward_fee);
    }

    public entry fun set_validator_reward_fee(_: &AdminCap, staking: &mut Staking, validator_reward_fee: u64) {
        staking::assert_version(staking);
        config::set_validator_reward_fee(staking::get_config_mut(staking), validator_reward_fee);
    }

    public entry fun set_service_fee(_: &AdminCap, staking: &mut Staking, service_fee: u64) {
        staking::assert_version(staking);
        config::set_service_fee(staking::get_config_mut(staking), service_fee);
    }

    public entry fun set_withdraw_time_limit(_: &AdminCap, staking: &mut Staking, withdraw_time_limit: u64) {
        staking::assert_version(staking);
        config::set_withdraw_time_limit(staking::get_config_mut(staking), withdraw_time_limit);
    }

    public entry fun set_validator_count(_: &AdminCap, staking: &mut Staking, validator_count: u64) {
        staking::assert_version(staking);
        config::set_validator_count(staking::get_config_mut(staking), validator_count);
    }

    public entry fun sort_validators(_: &AdminCap, staking: &mut Staking, validators: vector<address>) {
        staking::assert_version(staking);
        staking::sort_validators(staking, validators);
    }

    /// Migrate the data version, this is called by the new package after upgrade.
    public entry fun migrate(_: &AdminCap, staking: &mut Staking) {
        staking::migrate(staking);
    }

    public entry fun collect_rewards_fee(_: &AdminCap, staking: &mut Staking, account: address, ctx: &mut TxContext) {
        abort 0
    }

    public entry fun collect_rewards_fee_v2(_: &AdminCap, wrapper: &mut SuiSystemState, staking: &mut Staking, account: address, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::collect_rewards_fee_v2(wrapper, staking, account, ctx);
    }

    public entry fun collect_service_fee(_: &AdminCap, staking: &mut Staking, account: address, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::collect_service_fee(staking, account, ctx);
    }

    public entry fun toggle_stake(_: &AdminCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_stake(staking, status);
    }

    public entry fun toggle_unstake(_: &AdminCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_unstake(staking, status);
    }

    public entry fun toggle_claim(_: &AdminCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_claim(staking, status);
    }


    /// Call `do_stake` at the end of every epoch.
    /// It stakes the users' SUI to validators to earn staking rewards.
    public entry fun do_stake(
        _: &AdminCap,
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
    public entry fun update_total_rewards_onchain(_: &AdminCap, staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::update_total_rewards_onchain(staking, wrapper, ctx);
    }

    /// Call `unstake_inactive_validators` after `update_total_rewards_onchain`.
    public entry fun unstake_inactive_validators(_: &AdminCap, staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::unstake_inactive_validators(staking, wrapper, ctx);
    }

    /// Call `do_unstake_onchain` at the begining of every epoch.
    /// It unstakes StakedSuis to approve the claim SUIs.
    public entry fun do_unstake_onchain(
        _: &AdminCap,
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
        _: &AdminCap,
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
    public entry fun update_validator_rewards(_: &AdminCap, staking: &mut Staking, wrapper: &mut SuiSystemState, validator: address, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::update_validator_rewards(staking, wrapper, validator, ctx);
    }

    /// Call `unstake_from_validator` to unstake some StakedSuis when the validators have many StakedSuis.
    /// If a validators have many StakedSuis, it has the risk of failing `update_validator_rewards`.
    public entry fun unstake_from_validator(
        _: &AdminCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validator: address,
        amount: u64,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::unstake_from_validator(staking, wrapper, validator, amount, ctx);
    }
}

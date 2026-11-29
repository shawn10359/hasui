module haedal::staking {

    use sui::sui::{SUI};
    use std::vector;
    use sui::coin::{Self, Coin, TreasuryCap};
    use sui::tx_context::{Self, TxContext};
    use sui::transfer;
    use sui::balance::{Self, Balance};
    use sui::object::{Self, ID, UID};
    use sui::event;
    use sui::clock::{Self, Clock};
    use sui::table::{Self, Table};
    use sui::vec_map::{Self, VecMap};
    use sui::dynamic_field;

    use sui_system::staking_pool::{Self, StakedSui};
    use sui_system::sui_system::{Self, SuiSystemState};

    use haedal::config::{Self, StakingConfig};
    use haedal::hasui::{HASUI};
    use haedal::vault::{Self, Vault};
    use haedal::util::{Self};
    use haedal::table_queue::{Self, TableQueue};

    friend haedal::manage;
    friend haedal::operate;
    friend haedal::breaker;
    friend haedal::minorsign;
    friend haedal::robot;

    const MIN_STAKING_THRESHOLD: u64 = 1_000_000_000; // 1 SUI
    //const UNSTAKE_TYPE_NORMAL: u8 = 0;
    //const UNSTAKE_TYPE_INSTANT: u8 = 1;
    const DEFAULT_DEPOSIT_FEE_RATE: u64 = 0;
    const DEFAULT_REWARD_FEE_RATE: u64 = 100_0000;
    const DEFAULT_VALIDATOR_REWARD_FEE_RATE: u64 = 0;
    const DEFAULT_SERVICE_FEE_RATE: u64 = 90_0000;
    const FEE_DENOMINATOR: u64 = 1000_0000;
    const EPOCH_FIRST_TWENTY_HOURS_MILI: u64 = 20*3600*1000;
    const EPOCH_DURATION: u64 = 24*3600*1000;
    const DEFAULT_VALIDATOR_COUNT: u64 = 10;
    const MAX_U64: u64 = 0xFFFFFFFFFFFFFFFF; // 18446744073709551615
    //const USER_SELECTED_VALIDATORS: vector<u8> = b"user_selected_validators";
    const EXCHANGE_RATE_PRECISION: u64 = 1_000_000;
    const PAUSE_CLAIM_KEY: vector<u8> = b"pause_claim_key";

    // Starting from 0, manually increment by 1 each time the program is upgraded.
    const PROGRAM_VERSION: u64 = 5;

    const EDataNotMatchProgram: u64 = 1;
    const EStakedSuiRewardsNotMatched: u64 = 2;
    const EInvalidStakeParas: u64 = 3;
    const EStakeNotEnoughSui: u64 = 4;
    const EStakeNoStsuiMint: u64 = 5;
    const EUnstakeNormalTicketLocking: u64 = 6;
    const EUnstakeNotEnoughSui: u64 = 7;
    const EUnstakeExceedMaxSuiAmount: u64 = 8;
    const EUnstakeInstantNoServiceFee: u64 = 9;
    //const EUnstakeNotEnoughStakedSui: u64 = 10;
    const EUnstakeNotZeroStSui: u64 = 11;
    const EStakePause: u64 = 12;
    const EUnstakePause: u64 = 13;
    //const EReservedForClaim: u64 = 14;
    //const ENoMinStakingThreshhold: u64 = 15;
    const EUnstakeNeedAmountIsNotZero: u64 = 16;
    const EClaimPause: u64 = 17;
    const EValidatorCountNotMatch: u64 = 18;
    const EValidatorNotFound: u64 = 19;
    const EInjectRewardsTooLow:u64 = 20;


    /// There is only one `Staking` share object.
    struct Staking has key {
        id: UID,
        /// used to control the package upgrade
        version: u64,
        /// configuration for the protol
        config: StakingConfig,
        /// keep user's staked sui in current epoch, will be staked in validators at the end of currnet epoch
        sui_vault: Vault<SUI>,
        /// keep the approved unstaked sui
        claim_sui_vault: Vault<SUI>,
        /// keep the protocol fee
        protocol_sui_vault: Vault<SUI>,
        /// keep the service fee for unstake instant
        service_sui_vault: Vault<SUI>,
        /// TreasuryCap of the wrapped token
        stsui_treasury_cap: TreasuryCap<HASUI>,
        /// total unstake normally tickets, waiting for admin to approve, it is ordered by the epoch ASC
        unstake_epochs: vector<EpochClaim>,
        /// total staked sui amount in history
        total_staked: u64,
        /// total unstaked sui amount in history
        total_unstaked: u64,
        /// total rewards in history
        total_rewards: u64,
        /// total protocol fees in history
        total_protocol_fees: u64,
        /// uncollected protocol fees
        uncollected_protocol_fees: u64,
        /// the number value for haSUI supply, convenient for computing and querying
        stsui_supply: u64,
        /// current unstaked but not yet claimed sui amount
        unclaimed_sui_amount: u64,
        pause_stake: bool,
        pause_unstake: bool,

        /// validators that have stakes, could be ordered by apy
        validators: vector<address>,
        /// pools for validators
        pools: Table<address, PoolInfo>,

        user_selected_validator_bals: VecMap<address, Balance<SUI>>,

        rewards_last_updated_epoch: u64
    }

    struct PoolInfo has store {
        staked_suis: TableQueue<StakedSui>,
        /// Total staked to this validator.
        total_staked: u64,
        /// The last updated rewards.
        rewards: u64,
    }

    /// `EpochClaim` records the claim amount of each epoch.
    struct EpochClaim has store {
        epoch: u64,
        amount: u64,
        approved: bool,
    }

    /// The Unstake Normal ticket, an NFT held by issuer to claim the SUI back.
    struct UnstakeTicket has key {
        id: UID,
        /// Timestamp unstake at
        unstake_timestamp_ms: u64,
        /// The original token amount
        st_amount: u64,
        /// The unstaked SUI amount
        sui_amount: u64,
        /// The claim epoch number
        claim_epoch: u64,
        /// Timestamp that the SUI can be claimed after
        claim_timestamp_ms: u64,
    }

    /// events
    struct UserStaked has copy, drop {
        owner: address,
        sui_amount: u64,
        st_amount: u64,
        validator: address,
    }

    struct UserInstantUnstaked has copy, drop {
        owner: address,
        sui_amount: u64,
        st_amount: u64,
    }

    struct UserNormalUnstaked has copy, drop {
        //ticket_id: ID,
        owner: address,
        /// The unstake epoch number
        epoch: u64,
        /// Timestamp that the unstake epoch started at
        epoch_timestamp_ms: u64,
        /// Timestamp unstake at
        unstake_timestamp_ms: u64,
        sui_amount: u64,
        st_amount: u64,
    }

    struct UserClaimed has copy, drop {
        /// UnstakeTicket ID
        id: ID, // ticket_id
        owner: address,
        sui_amount: u64,
    }

    struct SystemStaked has copy, drop {
        staked_sui_id: ID,
        /// The stake epoch number
        epoch: u64,
        sui_amount: u64,
        validator: address,
    }

    struct SystemUnstaked has copy, drop {
        /// The unstake epoch number
        epoch: u64,
        sui_amount: u64,
        approved_amount: u64,
    }

    struct PoolSystemUnstaked has copy, drop {
        validator: address,
        epoch: u64,
        sui_amount: u64,
        unstaked_all: bool,
    }

    struct SuiRewardsUpdated has copy, drop {
        old: u64,
        new: u64,
        fee: u64,
    }

    struct RewardsFeeCollected has copy, drop {
        owner: address,
        sui_amount: u64,
    }

    /// Unstake instant fee
    struct ServiceFeeCollected has copy, drop {
        owner: address,
        sui_amount: u64,
    }

    struct VersionUpdated has copy, drop {
        old: u64,
        new: u64,
    }

    struct ExchangeRateUpdated has copy, drop {
        old: u64,
        new: u64,
    }

    struct RewardsInjected has copy, drop {
        owner: address,
        sui_amount: u64,
    }

    /// call this after the module is deployed, and only can call it once
    public(friend) fun initialize(cap: TreasuryCap<HASUI>, ctx: &mut TxContext) {
        let sc = config::new(DEFAULT_DEPOSIT_FEE_RATE,
            DEFAULT_REWARD_FEE_RATE, DEFAULT_VALIDATOR_REWARD_FEE_RATE,
             DEFAULT_SERVICE_FEE_RATE, EPOCH_FIRST_TWENTY_HOURS_MILI, DEFAULT_VALIDATOR_COUNT);
        let staking_object = Staking {
            id: object::new(ctx),
            version: PROGRAM_VERSION, // used to control the data version, init start from PROGRAM_VERSION
            config: sc,
            sui_vault: vault::new<SUI>(ctx),
            claim_sui_vault: vault::new<SUI>(ctx),
            protocol_sui_vault: vault::new<SUI>(ctx),
            service_sui_vault: vault::new<SUI>(ctx),
            stsui_treasury_cap: cap,
            unstake_epochs: vector::empty(),
            total_staked: 0,
            total_unstaked: 0,
            total_rewards: 0,
            total_protocol_fees: 0,
            uncollected_protocol_fees: 0,
            stsui_supply: 0,
            unclaimed_sui_amount: 0,
            pause_stake: false,
            pause_unstake: false,
            validators: vector::empty<address>(),
            pools: table::new(ctx),
            user_selected_validator_bals: vec_map::empty(),
            rewards_last_updated_epoch: 0,
        };
        transfer::share_object<Staking>(staking_object);
    }

    /// Inject rewards.
    public fun inject_rewards(_wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<SUI>, ctx: &mut TxContext) {
        assert_version(staking);
        let input_sui_amount = coin::value(&input);
        assert!(input_sui_amount > 0, EInjectRewardsTooLow);
        assert!(staking.stsui_supply > 0, EDataNotMatchProgram);
        vault::deposit(&mut staking.sui_vault, coin::into_balance(input));

        let old_exchange_rate = get_exchange_rate(staking);
        let old_total_rewards = staking.total_rewards;

        // accumluate to the total_rewards
        staking.total_rewards = staking.total_rewards + input_sui_amount;

        event::emit(RewardsInjected {
            owner: tx_context::sender(ctx),
            sui_amount: input_sui_amount,
        });

        event::emit(SuiRewardsUpdated{old: old_total_rewards, new: staking.total_rewards, fee: 0});

        event::emit(ExchangeRateUpdated{old: old_exchange_rate, new: get_exchange_rate(staking)});
    }

    /// stake and return haSUI
    public fun request_stake_coin(wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<SUI>, validator: address, ctx: &mut TxContext): Coin<HASUI> {
        assert_version(staking);
        assert!(!staking.pause_stake, EStakePause);
        // calculate the haSUI amount
        let input_sui_amount = coin::value(&input);
        assert!(input_sui_amount >= MIN_STAKING_THRESHOLD, EStakeNotEnoughSui);
        let amount = get_stsui_by_sui(staking, input_sui_amount);
        assert!(amount > 0, EStakeNoStsuiMint);

        // mint haSUI and transfer to sender
        let sender = tx_context::sender(ctx);
        let ret = coin::mint(&mut staking.stsui_treasury_cap, amount, ctx);

        let active_validators = sui_system::active_validator_addresses(wrapper);
        // user does not select a validator, or selects a invalid validator, just let protocol to select a validator
        if (validator == @0x0 || !is_active_validator(validator, &active_validators)) {
            // deposit sui to vault, and wait for staking later
            vault::deposit(&mut staking.sui_vault, coin::into_balance(input));
        } else { // user selects a validator
            save_user_selected_staking(staking, input, validator);
        };

        // update the counters
        staking.total_staked = staking.total_staked + input_sui_amount;
        staking.stsui_supply = coin::total_supply(&staking.stsui_treasury_cap);

        event::emit(UserStaked {
            owner: sender,
            sui_amount: input_sui_amount,
            st_amount: amount,
            validator: validator,
        });

        ret
    }

    public fun import_stake_sui_vec(wrapper: &mut SuiSystemState, staking: &mut Staking, inputs: vector<StakedSui>, validator: address, ctx: &mut TxContext): Coin<HASUI>  {
        let input_bal = balance::zero();
        while (vector::length(&inputs) > 0) {
            let withdraw_bal = sui_system::request_withdraw_stake_non_entry(wrapper, vector::pop_back(&mut inputs), ctx);
            balance::join(&mut input_bal, withdraw_bal);
        };
        vector::destroy_empty(inputs);

        request_stake_coin(wrapper, staking, coin::from_balance(input_bal, ctx), validator, ctx)
    }

    /// each validator have a balance for user SUI
    fun save_user_selected_staking(staking: &mut Staking, input: Coin<SUI>, validator: address) {
        if (!vec_map::contains(&staking.user_selected_validator_bals, &validator)) {
            vec_map::insert(&mut staking.user_selected_validator_bals, validator, balance::zero());
        };
        let validator_balance = vec_map::get_mut(&mut staking.user_selected_validator_bals, &validator);
        balance::join(validator_balance, coin::into_balance(input));
    }

    public fun request_unstake_instant(staking: &mut Staking, input: Coin<HASUI>, ctx: &mut TxContext) {
        abort 0
    }

    public fun request_unstake_instant_v2(wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<HASUI>, ctx: &mut TxContext) {
        transfer::public_transfer(request_unstake_instant_coin(wrapper, staking, input, ctx), tx_context::sender(ctx));
    }

    public fun request_unstake_instant_coin(wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<HASUI>, ctx: &mut TxContext): Coin<SUI> {
        assert_version(staking);
        assert!(!staking.pause_unstake, EUnstakePause);
        // calculate the sui amount
        let input_stsui_amount = coin::value(&input);
        let max_exchange_sui_amount = get_sui_by_stsui(staking, input_stsui_amount);
        assert!(input_stsui_amount > 0, EUnstakeNotZeroStSui);
        assert!(max_exchange_sui_amount <= get_total_sui(staking) && max_exchange_sui_amount >= MIN_STAKING_THRESHOLD, EUnstakeExceedMaxSuiAmount);

        // transfer the available sui to sender, and collect service fee
        let sender = tx_context::sender(ctx);
        let bal = withdraw_sui(wrapper, staking, max_exchange_sui_amount,true, ctx);
        let service_fee = config::get_service_fee(&staking.config);
        let fee_amount = ((max_exchange_sui_amount as u128) * (service_fee as u128) / (FEE_DENOMINATOR as u128) as u64);
        // no service fee or service fee must be greater 0
        //assert!((service_fee == 0 || fee_amount > 0), EUnstakeInstantNoServiceFee);
        let fee_bal = balance::split(&mut bal, fee_amount);
        vault::deposit(&mut staking.service_sui_vault, fee_bal);

        // burn all the haSUI
        coin::burn(&mut staking.stsui_treasury_cap, input);

        event::emit(UserInstantUnstaked {
            owner: sender,
            sui_amount: max_exchange_sui_amount,
            st_amount: input_stsui_amount,
        });

        // update the counters
        staking.total_unstaked = staking.total_unstaked + max_exchange_sui_amount;
        staking.stsui_supply = coin::total_supply(&staking.stsui_treasury_cap);

        coin::from_balance(bal, ctx)
    }

    public fun request_unstake_delay(staking: &mut Staking, clock: &Clock, input: Coin<HASUI>, ctx: &mut TxContext) {
        assert_version(staking);
        assert!(!staking.pause_unstake, EUnstakePause);
        // calculate the sui amount
        let input_stsui_amount = coin::value(&input);
        let max_exchange_sui_amount = get_sui_by_stsui(staking, input_stsui_amount);
        assert!(input_stsui_amount > 0, EUnstakeNotZeroStSui);
        assert!(max_exchange_sui_amount <= get_total_sui(staking) && max_exchange_sui_amount >= MIN_STAKING_THRESHOLD, EUnstakeExceedMaxSuiAmount);

        let epoch = tx_context::epoch(ctx);
        let epoch_timestamp_ms = tx_context::epoch_timestamp_ms(ctx);
        let now_ms = clock::timestamp_ms(clock);

        // unstaked SUI can be claim in epoch+1 or epoch+2
        let claim_delay_time = EPOCH_DURATION;
        let claim_epoch = epoch + 1;
        let limit = config::get_withdraw_time_limit(&staking.config);
        if (now_ms > epoch_timestamp_ms + limit) {
            claim_epoch = claim_epoch + 1;
            claim_delay_time = claim_delay_time + EPOCH_DURATION;
        };

        // create a ticket to request more sui, the sender need to claim after approved
        let ut = UnstakeTicket {
            id: object::new(ctx),
            unstake_timestamp_ms: now_ms,
            st_amount: input_stsui_amount,
            sui_amount: max_exchange_sui_amount,
            claim_epoch: claim_epoch,
            claim_timestamp_ms: epoch_timestamp_ms+claim_delay_time,
        };
        let sender = tx_context::sender(ctx);
        transfer::transfer(ut, sender);

        // burn all the haSUI
        coin::burn(&mut staking.stsui_treasury_cap, input);

        event::emit(UserNormalUnstaked {
            owner: sender,
            epoch: epoch,
            epoch_timestamp_ms: epoch_timestamp_ms,
            unstake_timestamp_ms: now_ms,
            sui_amount: max_exchange_sui_amount,
            st_amount: input_stsui_amount,
        });

        // update the counters
        staking.total_unstaked = staking.total_unstaked + max_exchange_sui_amount;
        staking.stsui_supply = coin::total_supply(&staking.stsui_treasury_cap);
        staking.unclaimed_sui_amount = staking.unclaimed_sui_amount + max_exchange_sui_amount;
    }

    /// claim the SUI back, and transfer SUI to user
    public fun claim(_staking: &mut Staking, _ticket: UnstakeTicket, _ctx: &mut TxContext) {
        abort 0
        //transfer::public_transfer(claim_coin(staking, ticket, ctx), tx_context::sender(ctx))
    }

    /// claim the SUI back, and return SUI coin
    public fun claim_coin(_staking: &mut Staking, _ticket: UnstakeTicket, _ctx: &mut TxContext): Coin<SUI> {
        abort 0
    }

    /// claim the SUI back, and transfer SUI to user
    public fun claim_v2(wrapper: &mut SuiSystemState, staking: &mut Staking, ticket: UnstakeTicket, ctx: &mut TxContext) {
        transfer::public_transfer(claim_coin_v2(wrapper, staking, ticket, ctx), tx_context::sender(ctx))
    }

    /// claim the SUI back, and return SUI coin
    public fun claim_coin_v2(wrapper: &mut SuiSystemState, staking: &mut Staking, ticket: UnstakeTicket, ctx: &mut TxContext): Coin<SUI> {
        assert_version(staking);
        assert!(!query_pause_claim(staking), EClaimPause);

        let UnstakeTicket { id, unstake_timestamp_ms:_, st_amount:_, sui_amount, claim_epoch, claim_timestamp_ms } = ticket;
        let key = object::uid_to_inner(&id);
        object::delete(id);

        let epoch = tx_context::epoch(ctx);
        let ts = tx_context::epoch_timestamp_ms(ctx);
        assert!(epoch>=claim_epoch, EUnstakeNormalTicketLocking);
        assert!(ts>=claim_timestamp_ms, EUnstakeNormalTicketLocking);

        // before unstake from validators, make sure the rewards are updated for current epoch
        //update_total_rewards_onchain(staking, wrapper, ctx); 

        // get SUI back from in order: claim_sui_vault -> sui_vault -> unstake from validators
        let (bal, need_amount) = vault::withdraw_max(&mut staking.claim_sui_vault, sui_amount);
        balance::join(&mut bal, withdraw_sui(wrapper, staking, need_amount,false, ctx));

        let sender = tx_context::sender(ctx);
        staking.unclaimed_sui_amount = staking.unclaimed_sui_amount - sui_amount;
        event::emit(UserClaimed {
            id: key,
            owner: sender,
            sui_amount,
        });

        coin::from_balance(bal, ctx)
    }

    // withdraw firstly from staking.sui_vault, then unstake from validators
    fun withdraw_sui(wrapper: &mut SuiSystemState, staking: &mut Staking, need_amount :u64, is_instant:bool, ctx: &mut TxContext): Balance<SUI> {
        // before unstake from validators, make sure the rewards are updated for current epoch
        let (bal, left_amount) = vault::withdraw_max(&mut staking.sui_vault, need_amount);
        need_amount = left_amount;
        // HAEDALSC-25
        if (is_instant) {
            // If you want to withdraw immediately, you need to subtract user_selected_validator_bals
            // This will undermine user autonomy, but overall it will increase user benefits.
            let validator_keys = vec_map::keys(&staking.user_selected_validator_bals);
            let i = 0;
            let length = vector::length(&validator_keys);
            
            while (i < length && need_amount > 0) {
                let validator = *vector::borrow(&validator_keys, i);
                let validator_balance = vec_map::get_mut(&mut staking.user_selected_validator_bals, &validator);
                let total_amount = balance::value(validator_balance);
                if (total_amount > 0) {
                    // Active validator, can be used for withdrawal
                    if (total_amount >= need_amount) {
                        balance::join(&mut bal, balance::split(validator_balance, need_amount));
                        need_amount = 0;
                    } else {
                        need_amount = need_amount - total_amount;
                        balance::join(&mut bal, balance::withdraw_all(validator_balance));
                    };
                };
                i = i + 1;
            };
        };

        if (need_amount > 0) {
            left_amount = need_amount;
            let unstaked_bal = balance::zero();
            let epoch = tx_context::epoch(ctx);
            let validators = staking.validators;
            let length = vector::length(&validators);
            let i = 0;
            while (i < length && need_amount > 0) {
                let validator = *vector::borrow(&validators, i);
                need_amount = do_validator_unstake(staking, wrapper, &mut unstaked_bal, validator, need_amount, epoch, ctx);
                i = i + 1;
            };

            assert!(need_amount == 0, EUnstakeNeedAmountIsNotZero);

            balance::join(&mut bal, balance::split(&mut unstaked_bal, left_amount));
            vault::deposit(&mut staking.sui_vault, unstaked_bal);
        };

        bal
    }

    public fun assert_version(staking: &Staking) {
        assert!(staking.version <= PROGRAM_VERSION, EDataNotMatchProgram);
    }

    public(friend) fun migrate(staking: &mut Staking) {
        assert!(staking.version < PROGRAM_VERSION, EDataNotMatchProgram);
        event::emit(VersionUpdated{old: staking.version, new: PROGRAM_VERSION});
        staking.version = PROGRAM_VERSION;
    }

    /// call this at the end of every epoch, and it can be called several times in one epoch
    public(friend) fun do_stake(
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>,
        ctx: &mut TxContext,
    ) {
        // get the active validators
        let active_validators = sui_system::active_validator_addresses(wrapper);

        // stake for user selected validators
        let inactive_validator_bals = stake_user_selected_validators(staking, wrapper, &active_validators, ctx);
        vault::deposit(&mut staking.sui_vault, inactive_validator_bals); // deposit inactive validator balances to sui_vault

        // calculate the amount to stake on each validator
        let validator_count = vector::length(&validators);
        assert!(validator_count > 0, EInvalidStakeParas);

        // select maxmum config_validator_count validators
        let config_validator_count = config::get_validator_count(&staking.config);
        if (config_validator_count < validator_count) {
            validator_count = config_validator_count;
        };

        // average staking among the validators and must satisfy the minimum amount
        let need_stake_amount = vault::vault_amount(&staking.sui_vault);
        let max_validator_count = need_stake_amount / MIN_STAKING_THRESHOLD; // each stake needs at least MIN_STAKING_THRESHOLD
        if (max_validator_count == 0) {
            return
        };
        if (validator_count > max_validator_count) {
            validator_count = max_validator_count;
        };
        let avg_amount = need_stake_amount / validator_count;

        let j = 0;
        while (j < validator_count)  {
            // do stake
            let validator_bal = vault::withdraw(&mut staking.sui_vault, avg_amount);
            let validator = *vector::borrow(&validators, j);
            stake_to_validator(validator_bal, staking, wrapper, validator, ctx);
            j = j + 1;
        };
    }

    /// call this at the begining of every epoch, and it can be called several times in one epoch
    public(friend) fun update_total_rewards_onchain(staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        let total_rewards_increased = 0;
        let current_epoch = tx_context::epoch(ctx);
        if (staking.rewards_last_updated_epoch >= current_epoch) {
            return
        };

        let validators = staking.validators;
        let length = vector::length(&staking.validators);
        let i = 0;
        while (i < length) {
            let validator = *vector::borrow(&validators, i);
            i = i + 1;
            let pool = table::borrow_mut(&mut staking.pools, validator);
            total_rewards_increased = total_rewards_increased + calculate_validator_pool_rewards_increase(wrapper, pool, current_epoch);
        };

        // update the total rewards and protocol fees
        let old_exchange_rate = get_exchange_rate(staking);

        // calculate the protocol fee
        let protocol_fee = config::get_reward_fee(&staking.config);
        let protocol_fee_rewards = ((total_rewards_increased as u128) * (protocol_fee as u128) / (FEE_DENOMINATOR as u128) as u64);
        staking.uncollected_protocol_fees = staking.uncollected_protocol_fees + protocol_fee_rewards;

        // update the total_rewards, it affects the exchange rate
        let old_total_rewards = staking.total_rewards;
        staking.total_rewards = staking.total_rewards + total_rewards_increased;

        event::emit(SuiRewardsUpdated{old: old_total_rewards, new: staking.total_rewards, fee: protocol_fee_rewards});

        event::emit(ExchangeRateUpdated{old: old_exchange_rate, new: get_exchange_rate(staking)});

        staking.rewards_last_updated_epoch = current_epoch;
    }

    /// call this at the begining of every epoch, and it can be called several times in one epoch
    public(friend) fun update_validator_rewards(staking: &mut Staking, wrapper: &mut SuiSystemState, validator: address, ctx: &mut TxContext) {
        if (!table::contains(&staking.pools, validator)) {
            return 
        };

        let total_rewards_increased = 0;
        let current_epoch = tx_context::epoch(ctx);

        let pool = table::borrow_mut(&mut staking.pools, validator);
        total_rewards_increased = total_rewards_increased + calculate_validator_pool_rewards_increase(wrapper, pool, current_epoch);

        // update the total rewards and protocol fees
        let old_exchange_rate = get_exchange_rate(staking);

        // calculate the protocol fee
        let protocol_fee = config::get_reward_fee(&staking.config);
        let protocol_fee_rewards = ((total_rewards_increased as u128) * (protocol_fee as u128) / (FEE_DENOMINATOR as u128) as u64);
        staking.uncollected_protocol_fees = staking.uncollected_protocol_fees + protocol_fee_rewards;

        // update the total_rewards, it affects the exchange rate
        let old_total_rewards = staking.total_rewards;
        staking.total_rewards = staking.total_rewards + total_rewards_increased;

        event::emit(SuiRewardsUpdated{old: old_total_rewards, new: staking.total_rewards, fee: protocol_fee_rewards});

        event::emit(ExchangeRateUpdated{old: old_exchange_rate, new: get_exchange_rate(staking)});
    }

    /// Unstake the `StakedSui` objects, and get the SUI back to the `claim_sui_vault`.
    public(friend) fun do_unstake_onchain_by_validator(
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        _validators: vector<address>, // asc sort by priority, often by apy
        ctx: &mut TxContext,
    ) {
        // before unstake from validators, make sure the rewards are updated for current epoch
        //update_total_rewards_onchain(staking, wrapper, ctx);

        // unstake the inactive validators
        unstake_inactive_validators(staking, wrapper, ctx);
    }

    public(friend) fun unstake_inactive_validators(staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        let active_validators = sui_system::active_validator_addresses(wrapper);

        let inactive_validators = vector::empty();
        let length = vector::length(&staking.validators);
        let i = 0;
        while (i < length) {
            let validator = *vector::borrow(&staking.validators, i);
            if (!is_active_validator(validator, &active_validators)) {
                vector::push_back(&mut inactive_validators, validator);
            };
            i = i + 1;
        };

        if (vector::length(&inactive_validators) > 0) {
            unstake_validator_pools(staking, wrapper, inactive_validators, ctx);
        };
    }

    /// Unstake the `StakedSui` objects, and get the SUI back to the `sui_vault`.
    public(friend) fun unstake_validator_pools(
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>, // the pools are removed or have risks
        ctx: &mut TxContext,
    ) {
        // before unstake from validators, make sure the rewards are updated for current epoch
        //update_total_rewards_onchain(staking, wrapper, ctx);
        let current_epoch = tx_context::epoch(ctx);

        let unstaked_bal = balance::zero();
        let length = vector::length(&validators);
        let i = 0;
        while (i < length ) {
            let validator = *vector::borrow(&validators, i);
             // MAX_U64 forces to withdraw all the SUI in this pool
            let _need_amount = do_validator_unstake(staking, wrapper, &mut unstaked_bal, validator, MAX_U64, current_epoch, ctx);
            i = i + 1;
        };

        // put back to sui vault, and will be re-staked on next stake
        vault::deposit(&mut staking.sui_vault, unstaked_bal);
    }

    /// Unstake the `StakedSui` objects, and get the SUI back to the `sui_vault`.
    public(friend) fun unstake_from_validator(
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validator: address, // the pools are removed or have risks
        amount: u64,
        ctx: &mut TxContext,
    ) {
        // before unstake from validators, make sure the rewards are updated for current epoch
        //update_total_rewards_onchain(staking, wrapper, ctx);
        let current_epoch = tx_context::epoch(ctx);

        let unstaked_bal = balance::zero();
        let _need_amount = do_validator_unstake(staking, wrapper, &mut unstaked_bal, validator, amount, current_epoch, ctx);

        // put back to sui vault, and will be re-staked on next stake
        vault::deposit(&mut staking.sui_vault, unstaked_bal);
    }

    /// Sort the validators.
    public(friend) fun sort_validators(staking: &mut Staking, validators: vector<address>) {
        let length = vector::length(&staking.validators);
        assert!(vector::length(&validators) == length, EValidatorCountNotMatch);

        let i = 0;
        while (i < length ) {
            let validator = vector::borrow(&staking.validators, i);
            assert!(vector::contains(&validators, validator), EValidatorNotFound);
            i = i + 1;
        };

        staking.validators = validators;
    }

    /// if user selected validators are active, just stake; otherwise, return the balances to let protocol select validators
    fun stake_user_selected_validators(staking: &mut Staking, wrapper: &mut SuiSystemState, active_validators: &vector<address>, ctx: &mut TxContext): Balance<SUI> {
        let (validators, validator_bals, inactive_validator_bals) = get_user_selected_validators(staking, active_validators);
        while (vector::length(&validator_bals) > 0) {
            let validator = vector::pop_back(&mut validators);
            let validator_bal = vector::pop_back(&mut validator_bals);
            stake_to_validator(validator_bal, staking, wrapper, validator, ctx);
        };

        vector::destroy_empty(validator_bals);
        return inactive_validator_bals
    }

    /// distinguish the active and inactive validators
    fun get_user_selected_validators(staking: &mut Staking, active_validators: &vector<address>):(vector<address>, vector<Balance<SUI>>, Balance<SUI>) {
        let inactive_validator_bals = balance::zero();
        let validators = vector::empty<address>();
        let validator_bals = vector::empty<Balance<SUI>>();

        while (!vec_map::is_empty(& staking.user_selected_validator_bals)) {
            let (validator, validator_bal) = vec_map::pop(&mut staking.user_selected_validator_bals);
            if (is_active_validator(validator, active_validators)) {
                // Although the node is active, the amount must also meet the minimum 1SUI
                if (balance::value(&validator_bal) >= MIN_STAKING_THRESHOLD) {
                    vector::push_back(&mut validators, validator);
                    vector::push_back(&mut validator_bals, validator_bal);
                }else{
                    balance::join(&mut inactive_validator_bals, validator_bal);
                }
            } else {
                // the validator is inactive or invalid, so fall back to let protocol select a validator
                balance::join(&mut inactive_validator_bals, validator_bal);
            };
        };

        return (validators, validator_bals, inactive_validator_bals)
    }

    /// call the stake method to stake to validator
    fun stake_to_validator(
        bal: Balance<SUI>,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validator: address,
        ctx: &mut TxContext,
    ) {
        // search the validator's pool
        if (!table::contains(&staking.pools, validator)) {
            let pool = PoolInfo  {
                staked_suis: table_queue::empty<StakedSui>(ctx),
                total_staked: 0,
                rewards: 0,
            };
            table::add(&mut staking.pools, validator, pool);
            vector::push_back(&mut staking.validators, validator);
        };
        let pool = table::borrow_mut(&mut staking.pools, validator);

        let amount = balance::value(&bal);
        pool.total_staked = pool.total_staked + amount;
        let staked_sui = sui_system::request_add_stake_non_entry(wrapper, coin::from_balance(bal, ctx), validator, ctx);

        // get the StakedSui info
        let staked_sui_id = object::id(&staked_sui);
        table_queue::push_back(&mut pool.staked_suis, staked_sui);

        event::emit(SystemStaked {
            staked_sui_id: staked_sui_id,
            epoch: tx_context::epoch(ctx),
            sui_amount: amount,
            validator: validator,
        });
    }

    fun is_active_validator(validator: address, active_validators: &vector<address>): bool {
        vector::contains(active_validators, &validator)
    }

    /// calculate all the StakedSui rewards, and store in the PoolInfo.rewards.
    fun calculate_validator_pool_rewards_increase(wrapper: &mut SuiSystemState, pool: &mut PoolInfo, current_epoch: u64): u64 {
        if (table_queue::length(&pool.staked_suis) == 0) {
            return 0
        };

        let pool_rewards = 0;
        let head = table_queue::head(&pool.staked_suis);
        let tail = table_queue::tail(&pool.staked_suis);
        let i = head;
        while (i < tail) {
            let staked_sui_ref = table_queue::borrow(&pool.staked_suis, i);
            pool_rewards = pool_rewards + calculate_staked_sui_rewards(wrapper, staked_sui_ref, current_epoch);
            i = i + 1;
        };

        // update pool rewards
        // possibly there are some splits of StakedSuis, which caused the rewards precision loss
        // we just keep the pool.rewards unchanged firstly, and only update when it increases.
        let pool_rewards_increased = 0;
        if (pool_rewards > pool.rewards) {
            pool_rewards_increased = pool_rewards - pool.rewards;
            pool.rewards = pool_rewards;
        };
        return pool_rewards_increased
    }

    fun calculate_staked_sui_rewards(wrapper: &mut SuiSystemState, staked_sui_ref: &StakedSui, current_epoch: u64): u64 {
        let pool_id = staking_pool::pool_id(staked_sui_ref);
        let principal = staking_pool::staked_sui_amount(staked_sui_ref);
        let stake_activation_epoch = staking_pool::stake_activation_epoch(staked_sui_ref);
        util::calculate_rewards(wrapper, pool_id, principal, stake_activation_epoch, current_epoch)
    }

    /// unstake from validator and try to get need_amount SUI
    fun do_validator_unstake(
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        unstaked_bal: &mut Balance<SUI>,
        validator: address,
        need_amount: u64,
        current_epoch: u64,
        ctx: &mut TxContext,
    ): u64 {
        if (!table::contains(&staking.pools, validator)) {
            return need_amount
        };

        let original_need_amount = need_amount;
        let unstaked_amount = 0;
        let pool = table::borrow_mut(&mut staking.pools, validator);
        while (need_amount > 0 && table_queue::length(&pool.staked_suis) > 0) {
            let staked_sui_ref = table_queue::borrow_front(&pool.staked_suis);

            let (left_principal, withdraw_principal) = get_split_amount(wrapper, staked_sui_ref, need_amount, current_epoch);
            // if (left_principal==0 && withdraw_principal==0) { // if met any StakedSui can't be withdrawed, all the followed StakedSui can't too.
            //     break
            // };

            //let left_rewards = 0;
            // decide whether withdraw entire or partial StakedSui
            let withdraw = if (left_principal > 0) {
                let staked_sui_ref = table_queue::borrow_front_mut(&mut pool.staked_suis);
                let withdraw = staking_pool::split(staked_sui_ref, withdraw_principal, ctx);
                //left_rewards = calculate_staked_sui_rewards(wrapper, staked_sui_ref, current_epoch);
                withdraw
            } else {
                table_queue::pop_front(&mut pool.staked_suis)
            };

            // withdraw and decrease the need_amount
            let (withdraw_principal, withdraw_rewards) = withdraw_staked_sui(wrapper, withdraw, unstaked_bal, ctx);
            unstaked_amount = unstaked_amount + withdraw_principal + withdraw_rewards;
            if (withdraw_principal+withdraw_rewards <= need_amount) {
                need_amount = need_amount - withdraw_principal - withdraw_rewards;
            } else {
                need_amount = 0;
            };

            // update the pool
            pool.total_staked = pool.total_staked - withdraw_principal;
            // there is a case, if the pool's rewards are not updated for a long time, if we withdraw a lot of StakedSui, 
            // the withdraw_rewards may be greater than pool.rewards.
            if (pool.rewards >= withdraw_rewards) {
                pool.rewards = pool.rewards - withdraw_rewards;
            } else {
                pool.rewards = 0;
            }
        };

        // destroy the empty pool
        let pool_empty = table_queue::is_empty(&pool.staked_suis);
        if (pool_empty) {
            let PoolInfo {staked_suis: staked_suis, total_staked:_, rewards:_} = table::remove(&mut staking.pools, validator);
            table_queue::destroy_empty(staked_suis);

            // remove from validators since no stakings
            let (found, j) = vector::index_of<address>(&staking.validators, &validator);
            if (found) {
                vector::remove(&mut staking.validators, j);
            };
        };

        // only emit event when there is any unstaking operation
        if (original_need_amount != need_amount) {
            event::emit(PoolSystemUnstaked {
                validator: validator,
                epoch: current_epoch,
                sui_amount: unstaked_amount,
                unstaked_all: pool_empty,
            });
        };

        return need_amount
    }

    /// return (left_principal, withdraw_principal)
    fun get_split_amount(wrapper: &mut SuiSystemState, staked_sui_ref: &StakedSui, need_amount: u64, current_epoch: u64): (u64, u64) {
        // let stake_activation_epoch = staking_pool::stake_activation_epoch(staked_sui_ref);
        // if (stake_activation_epoch > current_epoch) { // can't be withdrawed
        //     return (0, 0) // return (0,0) to tell caller, it can't be withdrawed and splitted
        // };

        // calculate total value of the staked_sui
        let principal = staking_pool::staked_sui_amount(staked_sui_ref);
        let rewards = calculate_staked_sui_rewards(wrapper, staked_sui_ref, current_epoch);
        let staked_sui_with_rewards = principal + rewards;

        // withdraw entire or partial of the statked_sui
        let (left_principal, withdraw_principal) = if (staked_sui_with_rewards <= need_amount) { // withdraw entire StakedSui
            (0, principal)
        } else { // split StakedSui and only withdraw partial
            let withdraw_principal = util::mul_div(need_amount, principal, staked_sui_with_rewards) + 1;
            //let left_principal = principal - withdraw_principal;

            let left_principal = if (principal >= withdraw_principal) {
                principal - withdraw_principal
            } else {
                withdraw_principal = principal;
                0
            };

            if (withdraw_principal >= MIN_STAKING_THRESHOLD) {
                if (left_principal >= MIN_STAKING_THRESHOLD) { // can be split
                    (left_principal, withdraw_principal)
                } else { // can't be split
                    (0, principal)
                }
            } else {
                if (principal >= 2*MIN_STAKING_THRESHOLD) { // can be split
                    (principal-MIN_STAKING_THRESHOLD, MIN_STAKING_THRESHOLD) // withdraw at least 1 SUI
                } else { // can't be split
                    (0, principal)
                }
            }
       };

       (left_principal, withdraw_principal)
    }

    /// withdraw StakedSui and return (principal, rewards)
    fun withdraw_staked_sui(wrapper: &mut SuiSystemState, staked_sui: StakedSui, unstaked_bal: &mut Balance<SUI>, ctx: &mut TxContext):(u64, u64) {
        // calculate total value of the staked_sui
        let principal = staking_pool::staked_sui_amount(&staked_sui);
        let rewards = calculate_staked_sui_rewards(wrapper, &staked_sui, tx_context::epoch(ctx));
        let withdraw_bal = sui_system::request_withdraw_stake_non_entry(wrapper, staked_sui, ctx);
        let withdraw_amount = balance::value(&withdraw_bal);
        assert!(withdraw_amount == principal + rewards, EStakedSuiRewardsNotMatched);

        balance::join(unstaked_bal, withdraw_bal);
        (principal, rewards)
    }

    public(friend) fun collect_rewards_fee(staking: &mut Staking, account: address, ctx: &mut TxContext) {
        abort 0
    }

    public(friend) fun collect_rewards_fee_v2(wrapper: &mut SuiSystemState, staking: &mut Staking, account: address, ctx: &mut TxContext) {
        let (bal, need_amount) = vault::withdraw_max(&mut staking.protocol_sui_vault, staking.uncollected_protocol_fees);
        balance::join(&mut bal, withdraw_sui(wrapper, staking, need_amount,false, ctx));

        staking.total_protocol_fees = staking.total_protocol_fees + staking.uncollected_protocol_fees;
        staking.uncollected_protocol_fees = 0;

        let sui_amount = balance::value(&bal);
        transfer::public_transfer(coin::from_balance(bal, ctx), account);

        event::emit(RewardsFeeCollected {
            owner: account,
            sui_amount,
        });
    }

    public(friend) fun collect_service_fee(staking: &mut Staking, account: address, ctx: &mut TxContext) {
        let sui_amount = vault::vault_amount(&staking.service_sui_vault);
        let bal = vault::withdraw(&mut staking.service_sui_vault, sui_amount);
        transfer::public_transfer(coin::from_balance(bal, ctx), account);

        event::emit(ServiceFeeCollected {
            owner: account,
            sui_amount,
        });
    }

    public fun get_stsui_by_sui(staking: &Staking, sui_amount: u64): u64 {
        let total_sui_amount_snapshot = get_total_sui(staking);
        if (total_sui_amount_snapshot == 0 || staking.stsui_supply == 0) {
            return sui_amount
        };

        let res = (staking.stsui_supply as u128)
                * (sui_amount as u128)
                / (total_sui_amount_snapshot as u128);
        (res as u64)
    }

    public fun get_sui_by_stsui(staking: &Staking, st_amount: u64): u64 {
        let total_sui_amount_snapshot = get_total_sui(staking);
        if (total_sui_amount_snapshot == 0 || staking.stsui_supply == 0) {
            return st_amount
        };

        let res = (total_sui_amount_snapshot as u128)
                * (st_amount as u128)
                / (staking.stsui_supply as u128);
        (res as u64)
    }

    /// sui -> haSUI , used off-chain
    public fun get_exchange_rate(staking: &Staking): u64 {
        let total_sui_amount_snapshot = get_total_sui(staking);
        if (total_sui_amount_snapshot == 0 || staking.stsui_supply == 0) {
            return EXCHANGE_RATE_PRECISION
        };

        ((total_sui_amount_snapshot as u128) * (EXCHANGE_RATE_PRECISION as u128) / (staking.stsui_supply as u128) as u64)
    }

    /// the total sui
    public fun get_total_sui(staking: &Staking): u64 {
        staking.total_staked + staking.total_rewards - staking.total_protocol_fees - staking.uncollected_protocol_fees - staking.total_unstaked
    }

    /// the total sui cap
    public fun get_total_sui_cap(staking: &Staking): u64 {
        get_total_sui(staking) + staking.unclaimed_sui_amount
    }

    public fun get_version(staking: &Staking): u64 {
        staking.version
    }

    public fun get_config_mut(staking: &mut Staking): &mut StakingConfig {
        assert_version(staking);
        &mut staking.config
    }

    public fun get_total_staked(staking: &Staking): u64 {
        staking.total_staked
    }
    public fun get_total_unstaked(staking: &Staking): u64 {
        staking.total_unstaked
    }
    public fun get_total_rewards(staking: &Staking): u64 {
        staking.total_rewards
    }
    public fun get_stsui_supply(staking: &Staking): u64 {
        staking.stsui_supply
    }

    public fun get_sui_vault_amount(staking: &Staking): u64 {
        vault::vault_amount(&staking.sui_vault)
    }
    public fun get_protocol_sui_vault_amount(staking: &Staking): u64 {
        vault::vault_amount(&staking.protocol_sui_vault)
    }
    public fun get_service_sui_vault_amount(staking: &Staking): u64 {
        vault::vault_amount(&staking.service_sui_vault)
    }
    public fun get_total_protocol_fees(staking: &Staking): u64 {
        staking.total_protocol_fees
    }
    public fun get_uncollected_protocol_fees(staking: &Staking): u64 {
        staking.uncollected_protocol_fees
    }
    public fun get_unclaimed_sui_amount(staking: &Staking): u64 {
        staking.unclaimed_sui_amount
    }

    public(friend) fun toggle_stake(staking: &mut Staking, status: bool) {
        staking.pause_stake = status;
    }

    public(friend) fun toggle_unstake(staking: &mut Staking, status: bool) {
        staking.pause_unstake = status;
    }

    public(friend) fun toggle_claim(staking: &mut Staking, status: bool) {
        if (!dynamic_field::exists_with_type<vector<u8>, bool>(&staking.id, PAUSE_CLAIM_KEY)) {
            dynamic_field::add(&mut staking.id, PAUSE_CLAIM_KEY, status);
        } else {
            *dynamic_field::borrow_mut(&mut staking.id, PAUSE_CLAIM_KEY) = status;
        }
    }

    public fun query_pause_claim(staking: &Staking): bool {
        if (dynamic_field::exists_with_type<vector<u8>, bool>(&staking.id, PAUSE_CLAIM_KEY)) {
            return *dynamic_field::borrow(&staking.id, PAUSE_CLAIM_KEY)
        } else {
            return false
        }
    }

    /// query used by offchain
    public fun get_staked_validators(staking: &Staking): vector<address> {
        staking.validators
    }

    public fun get_cached_validator_number(staking: &Staking): u64 {
        vec_map::size(&staking.user_selected_validator_bals)
    }

    public fun get_staked_validator(staking: &Staking, validator: address): bool {
        vector::contains(&staking.validators, &validator)
    }

    struct ValidatorStakedInfo has store {
        /// Validator address.
        validator: address,
        /// Total staked to this validator.
        total_staked: u64,
        /// The last updated rewards.
        rewards: u64,
        /// Total StakedSui object number.
        staked_sui_count: u64
    }
    public fun get_validator_staked_info(staking: &Staking): vector<ValidatorStakedInfo> {
        let ret =  vector::empty<ValidatorStakedInfo>();
        let length = vector::length(&staking.validators);
        let i = 0;
        while (i < length) {
            let validator = *vector::borrow(&staking.validators, i);
            i = i + 1;
            let pool = table::borrow(&staking.pools, validator);
            vector::push_back(&mut ret, ValidatorStakedInfo{ validator, total_staked: pool.total_staked, rewards: pool.rewards, staked_sui_count: table_queue::length(&pool.staked_suis) });
        };

        ret
    }

    public fun get_all_current_validator_staked_info(staking: &Staking, wrapper: &mut SuiSystemState, ctx: &TxContext): vector<ValidatorStakedInfo> {
        let ret =  vector::empty<ValidatorStakedInfo>();
        let validators = staking.validators;
        let length = vector::length(&staking.validators);
        let i = 0;
        while (i < length) {
            let validator = *vector::borrow(&validators, i);
            i = i + 1;
            vector::push_back(&mut ret, get_current_validator_staked_info(staking, wrapper, validator, ctx));
        };

        ret
    }

    public fun get_current_validator_staked_info(staking: &Staking, wrapper: &mut SuiSystemState, validator: address, ctx: &TxContext): ValidatorStakedInfo {
        let pool = table::borrow(&staking.pools, validator);
        let ret = ValidatorStakedInfo{ validator, total_staked: 0, rewards:0, staked_sui_count: table_queue::length(&pool.staked_suis) };
        if (ret.staked_sui_count == 0) {
            return ret
        };

        let tail = table_queue::tail(&pool.staked_suis);
        let i = table_queue::head(&pool.staked_suis);
        while (i < tail) {
            let staked_sui_ref = table_queue::borrow(&pool.staked_suis, i);
            ret.total_staked = ret.total_staked + staking_pool::staked_sui_amount(staked_sui_ref);
            ret.rewards = ret.rewards + calculate_staked_sui_rewards(wrapper, staked_sui_ref, tx_context::epoch(ctx));
            i = i + 1;
        };

        ret
    }

    struct ValidatorStakedInfoV2 has store {
        /// Validator address.
        validator: address,
        /// Total staked to this validator.
        total_staked: u64,
        /// The last updated rewards.
        rewards: u64,
        /// Total StakedSui object number.
        staked_sui_count: u64,

        pool_id: ID,
        exchange_rates_unexisted_epoches: vector<u64>,
        stake_activation_epoches: vector<u64>,
    }
    public fun get_current_validator_staked_info_detail_vector(staking: &Staking, wrapper: &mut SuiSystemState, recalc: bool, ctx: &TxContext): vector<ValidatorStakedInfoV2> {
        let ret =  vector::empty<ValidatorStakedInfoV2>();
        let length = vector::length(&staking.validators);
        let i = 0;
        while (i < length) {
            let validator = *vector::borrow(&staking.validators, i);
            i = i + 1;
            vector::push_back(&mut ret, get_current_validator_staked_info_detail_single(staking, wrapper, validator, recalc, ctx));
        };

        ret
    }

    public fun destroy_ValidatorStakedInfoV2(vsi: ValidatorStakedInfoV2) {
        let ValidatorStakedInfoV2 {
            validator: _,
            total_staked: _,
            rewards: _,
            staked_sui_count: _,
            pool_id: _,
            exchange_rates_unexisted_epoches: _,
            stake_activation_epoches: _,
        } = vsi;
    }

    public fun get_current_validator_staked_info_detail_single(staking: &Staking, wrapper: &mut SuiSystemState, validator: address, recalc: bool, ctx: &TxContext): ValidatorStakedInfoV2 {
        let pool = table::borrow(&staking.pools, validator);
        let ret = ValidatorStakedInfoV2{ validator, total_staked: pool.total_staked, rewards: pool.rewards, staked_sui_count: table_queue::length(&pool.staked_suis),
            pool_id: object::id(staking),
            exchange_rates_unexisted_epoches: vector<u64>[],
            stake_activation_epoches: vector<u64>[],
        };
        if (ret.staked_sui_count == 0) {
            return ret
        };

        if (recalc) {
            ret.total_staked = 0;
            ret.rewards = 0;
        };

        let epoch_map = vec_map::empty<u64, u64>();

        let current_epoch = tx_context::epoch(ctx);
        let tail = table_queue::tail(&pool.staked_suis);
        let i = table_queue::head(&pool.staked_suis);
        while (i < tail) {
            let staked_sui_ref = table_queue::borrow(&pool.staked_suis, i);
            if (recalc) {
                ret.total_staked = ret.total_staked + staking_pool::staked_sui_amount(staked_sui_ref);
                ret.rewards = ret.rewards + calculate_staked_sui_rewards(wrapper, staked_sui_ref, current_epoch);
            };

            let stake_activation_epoch = staking_pool::stake_activation_epoch(staked_sui_ref);
            ret.pool_id = staking_pool::pool_id(staked_sui_ref);
            let exchange_rates = sui_system::pool_exchange_rates(wrapper, &ret.pool_id);
            if (!table::contains(exchange_rates, current_epoch)) {
                if (!vec_map::contains(&epoch_map, &current_epoch)) {
                    vector::push_back(&mut ret.exchange_rates_unexisted_epoches, current_epoch);
                    vec_map::insert(&mut epoch_map, current_epoch, 0);
                };
            };
            if (!table::contains(exchange_rates, stake_activation_epoch)) {
                if (!vec_map::contains(&epoch_map, &stake_activation_epoch)) {
                    vector::push_back(&mut ret.exchange_rates_unexisted_epoches, stake_activation_epoch);
                    vec_map::insert(&mut epoch_map, stake_activation_epoch, 0);
                };
            };
            vector::push_back(&mut ret.stake_activation_epoches, stake_activation_epoch);

            i = i + 1;
        };

        ret
    }


    struct UserSelectedStaking has drop {
        validator: address,
        amount: u64
    }
    public fun get_user_selected_staking(staking: &mut Staking): vector<UserSelectedStaking> {
        let ret =  vector::empty<UserSelectedStaking>();
        let keys = vec_map::keys(&staking.user_selected_validator_bals);
        let length = vector::length(&keys);
        let i = 0;
        while (i < length){
            let validator = vector::borrow(&keys, i);
            let validator_balance = vec_map::get(&staking.user_selected_validator_bals, validator);
            vector::push_back(&mut ret, UserSelectedStaking{ validator: *validator, amount: balance::value(validator_balance)});
            i = i + 1;
        };

        ret
    }

    /// getters for UnstakeTicket
    public fun ticket_unstake_timestamp_ms(ticket: &UnstakeTicket): u64 {
        ticket.unstake_timestamp_ms
    }
    public fun ticket_st_amount(ticket: &UnstakeTicket): u64 {
        ticket.st_amount
    }
    public fun ticket_sui_amount(ticket: &UnstakeTicket): u64 {
        ticket.sui_amount
    }
    public fun ticket_claim_epoch(ticket: &UnstakeTicket): u64 {
        ticket.claim_epoch
    }
    public fun ticket_claim_timestamp_ms(ticket: &UnstakeTicket): u64 {
        ticket.claim_timestamp_ms
    }

}

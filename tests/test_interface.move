#[test_only]
module haedal::test_interface {
    use sui::tx_context;
    use sui::balance;

    use sui::transfer;
    use sui::clock::{Self, Clock};
    use sui::coin::{Self, Coin};
    use sui::test_scenario::{Self, Scenario};
    use sui_system::sui_system::{Self, SuiSystemState};
    use haedal::hasui::{Self, HASUI};
    use haedal::staking;
    use haedal::manage;
    use haedal::interface;
    use haedal::config;
    use haedal::haedal_test::{Self, assert_gt, assert_lt};
    use std::debug;
    use sui::test_utils;
    use sui::test_utils::assert_eq;
    use std::vector;

    use sui_system::governance_test_utils::{
        Self,
        add_validator,
        add_validator_candidate,
        advance_epoch,
        advance_epoch_with_reward_amounts,
        create_validator_for_testing,
        create_sui_system_state_for_testing,
        stake_with,
        remove_validator,
        remove_validator_candidate,
        total_sui_balance,
        unstake,
    };

    use sui_system::staking_pool::{Self, StakedSui};
    use haedal::util;


    const VALIDATOR_ADDR_1: address = @0x1;
    const VALIDATOR_ADDR_2: address = @0x2;

    const STAKER_ADDR_1: address = @0x42;
    const STAKER_ADDR_2: address = @0x43;
    const STAKER_ADDR_3: address = @0x44;

    const NEW_VALIDATOR_ADDR: address = @0x1a4623343cd42be47d67314fce0ad042f3c82685544bc91d8c11d24e74ba7357;
    // Generated with seed [0;32]
    const NEW_VALIDATOR_PUBKEY: vector<u8> = x"99f25ef61f8032b914636460982c5cc6f134ef1ddae76657f2cbfec1ebfc8d097374080df6fcf0dcb8bc4b0d8e0af5d80ebbff2b4c599f54f42d6312dfc314276078c1cc347ebbbec5198be258513f386b930d02c2749a803e2330955ebd1a10";
    // Generated using [fn test_proof_of_possession]
    const NEW_VALIDATOR_POP: vector<u8> = x"8b93fc1b33379e2796d361c4056f0f04ad5aea7f4a8c02eaac57340ff09b6dc158eb1945eece103319167f420daf0cb3";

    const MIST_PER_SUI: u64 = 1_000_000_000;



    const TEST_DEPLOYER: address = @0x7869616f70656e67;
    const TEST_STAKER_1: address = @0x1234;
    const TEST_STAKER_2: address = @0x1235;


    #[test]
    fun test_exchange_rate_without_rewards() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        // test unstake_delay
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change
        advance_epoch(scenario);
        let delta_ms = 24*3600*1000;
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // claim
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        assert!(amount == coin::value(&sc), 1);
        transfer::public_transfer(sc, TEST_STAKER_1);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_get_current_validator_staked_info_detail_vector() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        // test unstake_delay
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // test get_current_validator_staked_info_detail_vector
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let vec = staking::get_current_validator_staked_info_detail_vector(&staking_object, &mut system_state, false, test_scenario::ctx(scenario));
        while (!vector::is_empty(&vec)) {
            let vsi = vector::pop_back(&mut vec);
            debug::print(&vsi);
            staking::destroy_ValidatorStakedInfoV2(vsi);
        };
        vector::destroy_empty(vec);
        let vec = staking::get_current_validator_staked_info_detail_vector(&staking_object, &mut system_state, true, test_scenario::ctx(scenario));
        while (!vector::is_empty(&vec)) {
            let vsi = vector::pop_back(&mut vec);
            debug::print(&vsi);
            staking::destroy_ValidatorStakedInfoV2(vsi);
        };
        vector::destroy_empty(vec);
        test_scenario::return_shared(system_state);

        // epoch change
        advance_epoch(scenario);
        let delta_ms = 24*3600*1000;
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // claim
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        assert!(amount == coin::value(&sc), 1);
        transfer::public_transfer(sc, TEST_STAKER_1);


        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_exchange_rate_with_rewards() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, and activate the StakedSui, no rewards generated
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, and produce rewards for the StakedSui
        advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // test unstake_delay
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, no rewards generated(can simulate the validator is down)
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // claim
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        test_utils::print(b"ticket");
        debug::print(&staking::ticket_st_amount(&ticket));
        debug::print(&staking::ticket_sui_amount(&ticket));

        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        assert!(amount <= coin::value(&sc), 1);
        test_utils::print(b"claim_coin");
        debug::print(&amount);
        debug::print(&coin::value(&sc));
        transfer::public_transfer(sc, TEST_STAKER_1);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }


    #[test]
    fun test_unstake_from_validator() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));


        // test in no pool case
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::unstake_from_validator(&admin_cap, &mut staking_object, &mut system_state,
            *vector::borrow(&validators, 0), 1000_000_000, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);


        // test in no pool case, there is some user staking but not staked to validators
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::unstake_from_validator(&admin_cap, &mut staking_object, &mut system_state,
            *vector::borrow(&validators, 0), 1000_000_000, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);


        // have staked to validators
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::unstake_from_validator(&admin_cap, &mut staking_object, &mut system_state,
            *vector::borrow(&validators, 0), 1000_000_000, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);
        

        // epoch change, and activate the StakedSui, no rewards generated
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, and produce rewards for the StakedSui
        advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // test unstake_delay
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, no rewards generated(can simulate the validator is down)
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // claim
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        test_utils::print(b"ticket");
        debug::print(&staking::ticket_st_amount(&ticket));
        debug::print(&staking::ticket_sui_amount(&ticket));

        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        assert!(amount <= coin::value(&sc), 1);
        test_utils::print(b"claim_coin");
        debug::print(&amount);
        debug::print(&coin::value(&sc));
        transfer::public_transfer(sc, TEST_STAKER_1);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_collect_fee_claim() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        // leave only 1 to make the Haedal protocol is not empty, so the last claim will success.
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI - 1, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, and activate the StakedSui, no rewards generated
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, and produce rewards for the StakedSui
        advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // collect fee
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::collect_rewards_fee_v2(&admin_cap, &mut system_state, &mut staking_object, TEST_DEPLOYER, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // test unstake_delay
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // do stake
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, no rewards generated(can simulate the validator is down)
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // collect fee
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::collect_rewards_fee_v2(&admin_cap, &mut system_state, &mut staking_object, TEST_DEPLOYER, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // claim
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        test_utils::print(b"ticket");
        debug::print(&staking::ticket_st_amount(&ticket));
        debug::print(&staking::ticket_sui_amount(&ticket));

        test_utils::print(b"before claim_coin");
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        //assert!(amount <= coin::value(&sc), 1);
        test_utils::print(b"claim_coin");
        debug::print(&amount);
        debug::print(&coin::value(&sc));
        transfer::public_transfer(sc, TEST_STAKER_1);


         // collect fee
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::collect_rewards_fee_v2(&admin_cap, &mut system_state, &mut staking_object, TEST_DEPLOYER, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_pool_empty() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // test stake in epoch n
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        assert_eq(staking::get_total_sui_cap(&staking_object), amount);
        assert_eq(staking::get_sui_vault_amount(&staking_object), amount);
        assert_eq(staking::get_total_rewards(&staking_object), 0);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // do stake in epoch n
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);
        
        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);

        // epoch change, and activate the StakedSui, no rewards generated
        advance_epoch_with_reward_amounts(0, 80, scenario);

        // approve in epoch n+1
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);
        // check, no rewards generated
        assert_eq(staking::get_total_rewards(&staking_object), 0);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // in this epoch, no stake&unstake operations 

        // do stake in epoch n+1
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);

        // epoch change, and produce rewards for the StakedSui
        advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve in epoch n+2
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);
        // check, rewards generated
        assert_gt(staking::get_total_rewards(&staking_object), 0);
        assert_gt(staking::get_exchange_rate(&staking_object), 1000000);
        let exchange_rate_in_epoch_2 = staking::get_exchange_rate(&staking_object);
        let rewards_in_epoch_2 = staking::get_total_rewards(&staking_object);

        // test unstake_delay in epoch n+2, unstake all the haSUI, the pool should be empty
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);

        // do stake in epoch n+2
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, no rewards generated(can simulate the validator is down)
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve in epoch n+3
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        let rewards_in_epoch_3 = staking::get_total_rewards(&staking_object);
        assert_eq(rewards_in_epoch_2, rewards_in_epoch_3);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // claim in epoch n+3
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        test_utils::print(b"ticket");
        debug::print(&staking::ticket_st_amount(&ticket));
        debug::print(&staking::ticket_sui_amount(&ticket));

        // let config_fee_rate = config::get_reward_fee(staking::get_config_mut(&staking_object));
        // let protocol_fee_rewards = ((total_rewards_increased as u128) * (protocol_fee as u128) / (FEE_DENOMINATOR as u128) as u64);
        //let protocol_fee_rewards = staking::get_uncollected_protocol_fees(&staking_object);
        let protocol_fee_rewards = staking::get_uncollected_protocol_fees(&staking_object);
        assert_eq(staking::ticket_sui_amount(&ticket), (amount+rewards_in_epoch_2)-protocol_fee_rewards); // problem
        test_utils::print(b"protocol_fee_rewards");
        debug::print(&amount);
        debug::print(&rewards_in_epoch_2);
        debug::print(&protocol_fee_rewards);
        debug::print(&(amount+rewards_in_epoch_2-protocol_fee_rewards));

        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        assert!(amount <= coin::value(&sc), 1);
        test_utils::print(b"claim_coin");
        debug::print(&amount);
        debug::print(&coin::value(&sc));
        transfer::public_transfer(sc, TEST_STAKER_1);

        test_utils::print(b"pool state after claim_coin");
        debug::print(&staking::get_total_staked(&staking_object));
        debug::print(&staking::get_total_rewards(&staking_object));
        debug::print(&staking::get_total_protocol_fees(&staking_object));
        debug::print(&staking::get_uncollected_protocol_fees(&staking_object));
        debug::print(&staking::get_total_unstaked(&staking_object));

        assert_eq(staking::get_total_sui_cap(&staking_object), 0);


        // pool is empty, and stake again, the exchange rate is reset to 1
        // test stake in epoch n+3
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        transfer::public_transfer(hc, TEST_STAKER_1);

        // sui and hasui amount is the same, the exchange rate is 1
        assert_eq(staking::get_total_sui_cap(&staking_object), amount);


        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_pool_empty_with_rewards_dust() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // test stake in epoch n
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  100 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        assert_eq(staking::get_total_sui_cap(&staking_object), amount);
        assert_eq(staking::get_sui_vault_amount(&staking_object), amount);
        assert_eq(staking::get_total_rewards(&staking_object), 0);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // do stake in epoch n
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);
        
        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);

        // epoch change, and activate the StakedSui, no rewards generated
        advance_epoch_with_reward_amounts(0, 80, scenario);

        // approve in epoch n+1
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);
        // check, no rewards generated
        assert_eq(staking::get_total_rewards(&staking_object), 0);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // test unstake_delay in epoch n+1, unstake all the haSUI, the pool should be empty
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // do stake in epoch n+1
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // check, all the SUI are staked to validators
        assert_eq(staking::get_sui_vault_amount(&staking_object), 0);

        // epoch change, and produce rewards for the StakedSui
        advance_epoch_with_reward_amounts(0, 80, scenario);
        let delta_ms = 24*3600*1000; // may need and one more day for the n+2 epoch to claim case
        tx_context::increment_epoch_timestamp(test_scenario::ctx(scenario), delta_ms);

        // approve in epoch n+2
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // check, rewards generated
        assert_gt(staking::get_total_rewards(&staking_object), 0);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);
        let exchange_rate_in_epoch_2 = staking::get_exchange_rate(&staking_object);
        let rewards_in_epoch_2 = staking::get_total_rewards(&staking_object);


        // claim in epoch n+3
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        test_utils::print(b"ticket");
        debug::print(&staking::ticket_st_amount(&ticket));
        debug::print(&staking::ticket_sui_amount(&ticket));

        assert_eq(staking::ticket_st_amount(&ticket), staking::ticket_sui_amount(&ticket));
        let protocol_fee_rewards = staking::get_uncollected_protocol_fees(&staking_object);
        assert_gt(protocol_fee_rewards, 0);

        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let sc = staking::claim_coin_v2(&mut system_state, &mut staking_object, ticket, test_scenario::ctx(scenario)); 
        test_scenario::return_shared(system_state);
        assert!(amount <= coin::value(&sc), 1);
        test_utils::print(b"claim_coin");
        debug::print(&amount);
        debug::print(&coin::value(&sc));
        transfer::public_transfer(sc, TEST_STAKER_1);

        test_utils::print(b"pool state after claim_coin");
        debug::print(&staking::get_total_staked(&staking_object));
        debug::print(&staking::get_total_rewards(&staking_object));
        debug::print(&staking::get_total_protocol_fees(&staking_object));
        debug::print(&staking::get_uncollected_protocol_fees(&staking_object));
        debug::print(&staking::get_total_unstaked(&staking_object));

        // sui and hasui amount is the same, the exchange rate is 1 
        assert_gt(staking::get_total_sui_cap(&staking_object), 0);


        // do stake in epoch n+2
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // epoch change, no rewards generated(can simulate the validator is down)
        advance_epoch(scenario);

        // approve in epoch n+3
        let validators = haedal_test::get_test_validators();
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        let rewards_in_epoch_3 = staking::get_total_rewards(&staking_object);
        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);


        // pool is empty, and stake again, the exchange rate is reset to 1
        // test stake in epoch n+3
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);

        assert_gt(staking::get_exchange_rate(&staking_object), 1000000);

        // test unstake_delay in epoch n+3, unstake all the haSUI, the pool should be empty
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, hc, test_scenario::ctx(scenario));

        assert_eq(staking::get_exchange_rate(&staking_object), 1000000);

        // check ticket in epoch n+3
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let ticket = test_scenario::take_from_sender<staking::UnstakeTicket>(scenario);
        test_utils::print(b"ticket");
        debug::print(&staking::ticket_st_amount(&ticket));
        debug::print(&staking::ticket_sui_amount(&ticket));

        assert_lt(staking::ticket_st_amount(&ticket), staking::ticket_sui_amount(&ticket));
        test_scenario::return_to_sender(scenario, ticket);




        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_user_selected_stake() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));


        assert!(staking::get_cached_validator_number(&staking_object) == 0, 1);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_1) == false, 2);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_2) == false, 3);

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 100 * MIST_PER_SUI;
        let hc = haedal_stake_to_validator(scenario, &mut staking_object, amount, VALIDATOR_ADDR_2);
        assert!(amount == coin::value(&hc), 1);
        transfer::public_transfer(hc, TEST_STAKER_1);

        assert!(staking::get_cached_validator_number(&staking_object) == 1, 4);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_1) == false, 5);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_2) == false, 6);


        // do stake
        //let validators = haedal_test::get_test_validators();
        let validators = vector[VALIDATOR_ADDR_1];
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        assert!(staking::get_cached_validator_number(&staking_object) == 0, 7);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_1) == false, 8);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_2) == true, 9);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_user_import() {
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund();

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;


        stake_with(TEST_STAKER_1, VALIDATOR_ADDR_1, 100, scenario);
        advance_epoch(scenario);
        // Add some rewards after the validator requests to leave. Since the validator is still active
        // this epoch, they should get the rewards from this epoch.
        advance_epoch_with_reward_amounts(0, 80, scenario);

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let staked_sui = test_scenario::take_from_sender<StakedSui>(scenario);
        let pool_id = staking_pool::pool_id(&staked_sui);
        let principal = staking_pool::staked_sui_amount(&staked_sui);
        let stake_activation_epoch = staking_pool::stake_activation_epoch(&staked_sui);
        let current_epoch = tx_context::epoch(test_scenario::ctx(scenario));

        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let rewards = util::calculate_rewards(&mut system_state, pool_id, principal, stake_activation_epoch, current_epoch);
        test_scenario::return_shared(system_state);

        assert_eq(staking_pool::staked_sui_amount(&staked_sui), 100 * MIST_PER_SUI);


        assert!(staking::get_cached_validator_number(&staking_object) == 0, 1);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_1) == false, 2);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_2) == false, 3);

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let hc = haedal_import_to_validator(scenario, &mut staking_object, staked_sui, VALIDATOR_ADDR_2);
        assert!(principal+rewards == coin::value(&hc), 1);
        transfer::public_transfer(hc, TEST_STAKER_1);

        assert!(staking::get_cached_validator_number(&staking_object) == 1, 4);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_1) == false, 5);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_2) == false, 6);


        // do stake
        //let validators = haedal_test::get_test_validators();
        let validators = vector[VALIDATOR_ADDR_1];
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        assert!(staking::get_cached_validator_number(&staking_object) == 0, 7);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_1) == false, 8);
        assert!(staking::get_staked_validator(&staking_object, VALIDATOR_ADDR_2) == true, 9);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }

    #[test]
    fun test_gas_cost_single() {
        test_gas_cost(1, 1);
    }

    #[test]
    fun test_gas_cost_multiple_10() {
        test_gas_cost(1, 10);
    }

    #[test]
    fun test_gas_cost_multiple_20() {
        test_gas_cost(1, 20);
    }

    #[test]
    fun test_gas_cost_multiple_100() {
        test_gas_cost(1, 100);
    }

    fun test_gas_cost(start_pos: u256, max_validator_count: u256) {
        let end_pos = start_pos + max_validator_count;
        // setup sui system
        haedal_test::set_up_sui_system_state_with_storage_fund_n(start_pos, end_pos);

        // setup haedal
        let (scenario_val, staking_object, admin_cap, clock_object) = haedal_test::haedal_test_setup(TEST_DEPLOYER);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        manage::set_validator_count(&admin_cap, &mut staking_object, 1);
        assert!(1 == config::get_validator_count(staking::get_config_mut(&mut staking_object)), 7);

        // test stake
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        let amount = 10000 * MIST_PER_SUI;
        let hc = haedal_stake(scenario, &mut staking_object, amount);
        assert!(amount == coin::value(&hc), 1);
        let withdraw = coin::split(&mut hc,  10000 * MIST_PER_SUI, test_scenario::ctx(scenario));
        transfer::public_transfer(hc, TEST_STAKER_1);

        // do stake
        let validators = haedal_test::get_test_validators_n(start_pos, end_pos);
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        manage::do_stake(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // test unstake_delay
        test_scenario::next_tx(scenario, TEST_STAKER_1);
        staking::request_unstake_delay(&mut staking_object, &clock_object, withdraw, test_scenario::ctx(scenario));

        // epoch change, and activate the StakedSui, no rewards generated
        advance_epoch(scenario);
        //advance_epoch_with_reward_amounts(0, 80, scenario);

        // approve
        let validators = haedal_test::get_test_validators_n(start_pos, end_pos);
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        haedal_update_validator_rewards(&admin_cap, &mut staking_object, &mut system_state, validators, test_scenario::ctx(scenario));
        test_scenario::return_shared(system_state);

        // returning admin_cap must be under TEST_DEPLOYER
        test_scenario::next_tx(scenario, TEST_DEPLOYER);
        haedal_test::haedal_test_tear_down(scenario_val, staking_object, admin_cap, clock_object);
    }


    public fun haedal_stake(
        scenario: &mut Scenario, staking: &mut staking::Staking, amount: u64
    ): Coin<HASUI> {
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let ctx = test_scenario::ctx(scenario);
        let ret = staking::request_stake_coin(&mut system_state, staking, coin::mint_for_testing(amount, ctx), @0x0, ctx);
        test_scenario::return_shared(system_state);
        ret
    }

    public fun haedal_stake_to_validator(
        scenario: &mut Scenario, staking: &mut staking::Staking, amount: u64, validator: address
    ): Coin<HASUI> {
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let ctx = test_scenario::ctx(scenario);
        let ret = staking::request_stake_coin(&mut system_state, staking, coin::mint_for_testing(amount, ctx), validator, ctx);
        test_scenario::return_shared(system_state);
        ret
    }

    public fun haedal_import_to_validator(
        scenario: &mut Scenario, staking: &mut staking::Staking, staked_sui: StakedSui, validator: address
    ): Coin<HASUI> {
        let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let ctx = test_scenario::ctx(scenario);
        let staked_sui_vec = vector[staked_sui];
        let ret = staking::import_stake_sui_vec(&mut system_state, staking, staked_sui_vec, validator, ctx);
        test_scenario::return_shared(system_state);
        ret
    }


    public fun haedal_update_validator_rewards(
        admin_cap: &manage::AdminCap, staking: &mut staking::Staking, system_state: &mut SuiSystemState, 
        validators: vector<address>, ctx: &mut tx_context::TxContext
    ) {
        //let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
        let length = vector::length(&validators);
        let i = 0;
        while (i < length) {
            let validator = *vector::borrow(&validators, i);
            i = i + 1;
            manage::update_validator_rewards(admin_cap, staking, system_state, validator, ctx);
        };
        //test_scenario::return_shared(system_state);
    }


}

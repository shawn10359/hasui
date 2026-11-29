#[test_only]
module haedal::test_calculate_rewards {
    use sui::transfer;
    use sui::tx_context;
    use sui::balance;

    use sui::coin::{Self, Coin};
    //use sui::test_scenario;
    use sui::test_scenario::{Self, Scenario};
    use sui_system::sui_system::{Self, SuiSystemState};
    use sui_system::staking_pool::{Self, StakedSui, PoolTokenExchangeRate};
    use sui::test_utils::assert_eq;
    use sui_system::validator_set;
    use sui::test_utils;
    use sui::table::{Self, Table};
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

    use haedal::hasui::{Self, HASUI};
    use haedal::staking;
    use haedal::manage;
    use haedal::interface;
    use haedal::config;
    use std::debug;
    use sui::address;
    use sui::bcs;

    use haedal::util;
    use haedal::haedal_test;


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

    
    // copied from sui_system test_earns_rewards_at_last_epoch() , and modify to test the haedal::util::calculate_rewards
    #[test]
    fun test_calculate_rewards() {
        haedal_test::set_up_sui_system_state_with_storage_fund();
        let scenario_val = test_scenario::begin(VALIDATOR_ADDR_1);
        let scenario = &mut scenario_val;

        test_utils::print(b"epoch before stake");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));


        stake_with(STAKER_ADDR_1, VALIDATOR_ADDR_1, 100, scenario);

        advance_epoch(scenario);

        test_utils::print(b"epoch after advance_epoch");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        remove_validator(VALIDATOR_ADDR_1, scenario);

        // Add some rewards after the validator requests to leave. Since the validator is still active
        // this epoch, they should get the rewards from this epoch.
        advance_epoch_with_reward_amounts(0, 80, scenario);

        test_utils::print(b"epoch after advance_epoch_with_reward_amounts");
        debug::print(&tx_context::epoch(test_scenario::ctx(scenario)));

        // Each validator pool gets 30 MIST and validators shares the 20 MIST from the storage fund
        // so validator gets another 10 MIST.
        let reward_amt = 15 * MIST_PER_SUI;
        let validator_reward_amt = 10 * MIST_PER_SUI;

        // Make sure stake withdrawal happens
        test_scenario::next_tx(scenario, STAKER_ADDR_1);
        {
            let system_state = test_scenario::take_shared<SuiSystemState>(scenario);
            let system_state_mut_ref = &mut system_state;

            let staked_sui = test_scenario::take_from_sender<StakedSui>(scenario);
            assert_eq(staking_pool::staked_sui_amount(&staked_sui), 100 * MIST_PER_SUI);

            // Unstake from VALIDATOR_ADDR_1
            assert_eq(total_sui_balance(STAKER_ADDR_1, scenario), 0);
            let ctx = test_scenario::ctx(scenario);
            //sui_system::request_withdraw_stake(system_state_mut_ref, staked_sui, ctx);


            ////////////////////// core test codes
            let pool_id = staking_pool::pool_id(&staked_sui);
            let principal = staking_pool::staked_sui_amount(&staked_sui);
            let stake_activation_epoch = staking_pool::stake_activation_epoch(&staked_sui);
            let current_epoch = tx_context::epoch(ctx);

            test_utils::print(b"stake_activation_epoch & current_epoch");
            debug::print(&stake_activation_epoch);
            debug::print(&tx_context::epoch(ctx));

            let withdrawn_stake = sui_system::request_withdraw_stake_non_entry(system_state_mut_ref, staked_sui, ctx);
            // check the rewards value
            let rewards = util::calculate_rewards(system_state_mut_ref, pool_id, principal, stake_activation_epoch, current_epoch);
            assert!(balance::value(&withdrawn_stake) == principal+rewards, 210);
            transfer::public_transfer(coin::from_balance(withdrawn_stake, ctx), tx_context::sender(ctx));

            test_utils::print(b"withdrawn_stake");
            debug::print(&principal);
            debug::print(&rewards);


            //////////////////////


            // Make sure they have all of their stake.
            assert_eq(total_sui_balance(STAKER_ADDR_1, scenario), 100 * MIST_PER_SUI + reward_amt);

            test_scenario::return_shared(system_state);
        };

        // Validator unstakes now.
        assert_eq(total_sui_balance(VALIDATOR_ADDR_1, scenario), 0);
        unstake(VALIDATOR_ADDR_1, 0, scenario);
        unstake(VALIDATOR_ADDR_1, 0, scenario);

        // Make sure have all of their stake. NB there is no epoch change. This is immediate.
        assert_eq(total_sui_balance(VALIDATOR_ADDR_1, scenario), 100 * MIST_PER_SUI + reward_amt + validator_reward_amt);

        test_scenario::end(scenario_val);
    }



    fun create_address(n: u256) {
        let i:u256 = 1;
        while (i<=n){
            let str = bcs::to_bytes(&i);
            let addr = address::from_bytes(str);
            //address::from_u256(i)
            i = i + 1;

            test_utils::print(b"create_address");
            debug::print(&addr);
        };
        
    }

    #[test]
    fun create_address_test() {
        haedal_test::get_test_validators_n(30, 33);
    }

}

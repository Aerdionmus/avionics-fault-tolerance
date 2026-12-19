library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_active_set_voter is
end entity tb_active_set_voter;

architecture test of tb_active_set_voter is
    type replica_record_t is record
        valid       : std_logic;
        sequence_id : std_logic_vector(15 downto 0);
        data        : std_logic_vector(15 downto 0);
    end record replica_record_t;

    type expected_result_t is record
        valid         : std_logic;
        sequence_id   : std_logic_vector(15 downto 0);
        data          : std_logic_vector(15 downto 0);
        agreement     : std_logic_vector(3 downto 0);
        outlier_valid : std_logic;
        outlier       : std_logic_vector(1 downto 0);
    end record expected_result_t;

    constant CURRENT_SEQUENCE_ID : std_logic_vector(15 downto 0) := x"1234";

    signal expected_sequence_id : std_logic_vector(15 downto 0);
    signal active_replica_mask  : std_logic_vector(3 downto 0);
    signal input_a              : replica_record_t;
    signal input_b              : replica_record_t;
    signal input_c              : replica_record_t;
    signal input_d              : replica_record_t;

    signal selected_result_valid       : std_logic;
    signal selected_result_sequence_id : std_logic_vector(15 downto 0);
    signal selected_result_data        : std_logic_vector(15 downto 0);
    signal agreement_mask              : std_logic_vector(3 downto 0);
    signal outlier_id_valid            : std_logic;
    signal outlier_id                  : std_logic_vector(1 downto 0);

    procedure run_case(
        constant case_name          : in string;
        signal driven_mask          : out std_logic_vector(3 downto 0);
        signal driven_expected_id   : out std_logic_vector(15 downto 0);
        signal driven_a             : out replica_record_t;
        signal driven_b             : out replica_record_t;
        signal driven_c             : out replica_record_t;
        signal driven_d             : out replica_record_t;
        constant test_mask          : in std_logic_vector(3 downto 0);
        constant record_a           : in replica_record_t;
        constant record_b           : in replica_record_t;
        constant record_c           : in replica_record_t;
        constant record_d           : in replica_record_t;
        constant expected           : in expected_result_t
    ) is
    begin
        driven_mask        <= test_mask;
        driven_expected_id <= CURRENT_SEQUENCE_ID;
        driven_a           <= record_a;
        driven_b           <= record_b;
        driven_c           <= record_c;
        driven_d           <= record_d;

        wait for 1 ns;

        assert selected_result_valid = expected.valid
            report case_name & ": selected_result_valid expected " &
                   std_logic'image(expected.valid) & ", actual " &
                   std_logic'image(selected_result_valid)
            severity error;
        assert selected_result_sequence_id = expected.sequence_id
            report case_name & ": selected_result_sequence_id expected " &
                   integer'image(to_integer(unsigned(expected.sequence_id))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(selected_result_sequence_id)))
            severity error;
        assert selected_result_data = expected.data
            report case_name & ": selected_result_data expected " &
                   integer'image(to_integer(unsigned(expected.data))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(selected_result_data)))
            severity error;
        assert agreement_mask = expected.agreement
            report case_name & ": agreement_mask expected " &
                   integer'image(to_integer(unsigned(expected.agreement))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(agreement_mask)))
            severity error;
        assert outlier_id_valid = expected.outlier_valid
            report case_name & ": outlier_id_valid expected " &
                   std_logic'image(expected.outlier_valid) & ", actual " &
                   std_logic'image(outlier_id_valid)
            severity error;
        assert outlier_id = expected.outlier
            report case_name & ": outlier_id expected " &
                   integer'image(to_integer(unsigned(expected.outlier))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(outlier_id)))
            severity error;
    end procedure run_case;
begin
    expected_sequence_id <= CURRENT_SEQUENCE_ID;

    dut : entity work.active_set_voter
        port map (
            expected_sequence_id => expected_sequence_id,
            active_replica_mask  => active_replica_mask,

            replica_a_valid       => input_a.valid,
            replica_a_sequence_id => input_a.sequence_id,
            replica_a_data        => input_a.data,
            replica_b_valid       => input_b.valid,
            replica_b_sequence_id => input_b.sequence_id,
            replica_b_data        => input_b.data,
            replica_c_valid       => input_c.valid,
            replica_c_sequence_id => input_c.sequence_id,
            replica_c_data        => input_c.data,
            replica_d_valid       => input_d.valid,
            replica_d_sequence_id => input_d.sequence_id,
            replica_d_data        => input_d.data,

            selected_result_valid       => selected_result_valid,
            selected_result_sequence_id => selected_result_sequence_id,
            selected_result_data        => selected_result_data,
            agreement_mask              => agreement_mask,
            outlier_id_valid            => outlier_id_valid,
            outlier_id                  => outlier_id
        );

    stimulus : process
    begin
        run_case(
            "initial triplex unanimous; inactive D differs",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA", "0111", '0', "00")
        );
        run_case(
            "initial triplex A/B pair",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0011", '1', "10")
        );
        run_case(
            "initial triplex A/C pair",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0101", '1', "01")
        );
        run_case(
            "initial triplex B/C pair",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0110", '1', "00")
        );
        run_case(
            "initial triplex all different",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"0F0F"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );
        run_case(
            "initial triplex A missing",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('0', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0110", '1', "00")
        );
        run_case(
            "initial triplex B missing",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0101", '1', "01")
        );
        run_case(
            "initial triplex C missing",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0011", '1', "10")
        );
        run_case(
            "initial triplex A stale sequence",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0111",
            ('1', x"1235", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"FFFF"),
            ('1', x"1234", x"AAAA", "0110", '1', "00")
        );

        run_case(
            "A-isolated B/C duplex agreement; inactive data ignored",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0110",
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"0F0F"),
            ('1', x"1234", x"AAAA", "0110", '0', "00")
        );
        run_case(
            "B-isolated A/C duplex agreement",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0101",
            ('1', x"1234", x"BBBB"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"BBBB"),
            ('1', x"1234", x"0F0F"),
            ('1', x"1234", x"BBBB", "0101", '0', "00")
        );
        run_case(
            "C-isolated A/B duplex agreement",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0011",
            ('1', x"1234", x"CCCC"),
            ('1', x"1234", x"CCCC"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"0F0F"),
            ('1', x"1234", x"CCCC", "0011", '0', "00")
        );
        run_case(
            "duplex disagreement",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0110",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );
        run_case(
            "duplex missing active replica",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0101",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"FFFF"),
            ('0', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );
        run_case(
            "duplex stale active sequence",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0011",
            ('1', x"1234", x"AAAA"),
            ('1', x"1235", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );

        run_case(
            "recovered B/C/D unanimous; inactive A differs",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD", "1110", '0', "00")
        );
        run_case(
            "recovered triplex B/C pair",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('1', x"1234", x"FFFF"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"DDDD", "0110", '1', "11")
        );
        run_case(
            "recovered triplex B/D pair",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('0', x"1234", x"FFFF"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD", "1010", '1', "10")
        );
        run_case(
            "recovered triplex C/D pair",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('0', x"1234", x"FFFF"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD", "1100", '1', "01")
        );
        run_case(
            "recovered triplex all different",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"BBBB"),
            ('1', x"1234", x"CCCC"),
            ('1', x"1234", x"DDDD"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );
        run_case(
            "recovered triplex D missing",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('1', x"1234", x"FFFF"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD"),
            ('0', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD", "0110", '1', "11")
        );
        run_case(
            "recovered triplex D stale sequence",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1110",
            ('1', x"1234", x"FFFF"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1234", x"DDDD"),
            ('1', x"1235", x"DDDD"),
            ('1', x"1234", x"DDDD", "0110", '1', "11")
        );

        run_case(
            "unsupported empty active mask",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "0000",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );
        run_case(
            "unsupported four-active mask",
            active_replica_mask, expected_sequence_id,
            input_a, input_b, input_c, input_d,
            "1111",
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "0000", '0', "00")
        );

        report "ACTIVE-SET VOTER TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;
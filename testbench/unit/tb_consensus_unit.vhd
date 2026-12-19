library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_consensus_unit is
end entity tb_consensus_unit;

architecture test of tb_consensus_unit is
    type replica_record_t is record
        valid      : std_logic;
        sequence_id : std_logic_vector(15 downto 0);
        data       : std_logic_vector(15 downto 0);
    end record replica_record_t;

    type expected_result_t is record
        valid             : std_logic;
        sequence_id       : std_logic_vector(15 downto 0);
        data              : std_logic_vector(15 downto 0);
        mask              : std_logic_vector(2 downto 0);
        outlier_valid     : std_logic;
        outlier           : std_logic_vector(1 downto 0);
    end record expected_result_t;

    constant CURRENT_SEQUENCE_ID : std_logic_vector(15 downto 0) := x"1234";

    signal expected_sequence_id : std_logic_vector(15 downto 0);

    signal input_a : replica_record_t;
    signal input_b : replica_record_t;
    signal input_c : replica_record_t;

    signal consensus_valid       : std_logic;
    signal consensus_sequence_id : std_logic_vector(15 downto 0);
    signal consensus_data        : std_logic_vector(15 downto 0);
    signal consensus_mask        : std_logic_vector(2 downto 0);
    signal outlier_id_valid      : std_logic;
    signal outlier_id            : std_logic_vector(1 downto 0);

    procedure run_case(
        constant case_name : in string;
        signal driven_a    : out replica_record_t;
        signal driven_b    : out replica_record_t;
        signal driven_c    : out replica_record_t;
        constant record_a  : in replica_record_t;
        constant record_b  : in replica_record_t;
        constant record_c  : in replica_record_t;
        constant expected  : in expected_result_t
    ) is
    begin
        driven_a <= record_a;
        driven_b <= record_b;
        driven_c <= record_c;

        wait for 1 ns;

        assert consensus_valid = expected.valid
            report case_name & ": consensus_valid expected " &
                   std_logic'image(expected.valid) & ", actual " &
                   std_logic'image(consensus_valid)
            severity error;
        assert consensus_sequence_id = expected.sequence_id
            report case_name & ": consensus_sequence_id expected " &
                   integer'image(to_integer(unsigned(expected.sequence_id))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(consensus_sequence_id)))
            severity error;
        assert consensus_data = expected.data
            report case_name & ": consensus_data expected " &
                   integer'image(to_integer(unsigned(expected.data))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(consensus_data)))
            severity error;
        assert consensus_mask = expected.mask
            report case_name & ": consensus_mask expected " &
                   integer'image(to_integer(unsigned(expected.mask))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(consensus_mask)))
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

    dut : entity work.consensus_unit
        port map (
            expected_sequence_id => expected_sequence_id,

            replica_a_valid       => input_a.valid,
            replica_a_sequence_id => input_a.sequence_id,
            replica_a_data        => input_a.data,

            replica_b_valid       => input_b.valid,
            replica_b_sequence_id => input_b.sequence_id,
            replica_b_data        => input_b.data,

            replica_c_valid       => input_c.valid,
            replica_c_sequence_id => input_c.sequence_id,
            replica_c_data        => input_c.data,

            consensus_valid       => consensus_valid,
            consensus_sequence_id => consensus_sequence_id,
            consensus_data        => consensus_data,
            consensus_mask        => consensus_mask,
            outlier_id_valid      => outlier_id_valid,
            outlier_id            => outlier_id
        );

    stimulus : process
    begin
        run_case(
            "three-way agreement",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "111", '0', "00")
        );
        run_case(
            "A/B agreement with C different",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA", "011", '1', "10")
        );
        run_case(
            "A/C agreement with B different",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "101", '1', "01")
        );
        run_case(
            "B/C agreement with A different",
            input_a, input_b, input_c,
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "110", '1', "00")
        );

        run_case(
            "A missing, B/C agree",
            input_a, input_b, input_c,
            ('0', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "110", '1', "00")
        );
        run_case(
            "B missing, A/C agree",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "101", '1', "01")
        );
        run_case(
            "C missing, A/B agree",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "011", '1', "10")
        );

        run_case(
            "A has incorrect sequence, B/C agree",
            input_a, input_b, input_c,
            ('1', x"1235", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "110", '1', "00")
        );
        run_case(
            "B has incorrect sequence, A/C agree",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1235", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA", "101", '1', "01")
        );
        run_case(
            "C has incorrect sequence, A/B agree",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"AAAA"),
            ('1', x"1235", x"AAAA"),
            ('1', x"1234", x"AAAA", "011", '1', "10")
        );

        run_case(
            "all three records different",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('1', x"1234", x"0F0F"),
            ('0', x"0000", x"0000", "000", '0', "00")
        );
        run_case(
            "only one valid record",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "000", '0', "00")
        );
        run_case(
            "no valid records",
            input_a, input_b, input_c,
            ('0', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('0', x"1234", x"AAAA"),
            ('0', x"0000", x"0000", "000", '0', "00")
        );
        run_case(
            "matching records have stale sequence IDs",
            input_a, input_b, input_c,
            ('1', x"1235", x"AAAA"),
            ('1', x"1235", x"AAAA"),
            ('1', x"1234", x"5555"),
            ('0', x"0000", x"0000", "000", '0', "00")
        );
        run_case(
            "valid records have mismatching sequence IDs",
            input_a, input_b, input_c,
            ('1', x"1234", x"AAAA"),
            ('1', x"1235", x"AAAA"),
            ('1', x"1236", x"AAAA"),
            ('0', x"0000", x"0000", "000", '0', "00")
        );

        report "CONSENSUS UNIT TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;

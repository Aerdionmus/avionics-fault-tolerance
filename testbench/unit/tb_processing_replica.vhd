library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_processing_replica is
end entity tb_processing_replica;

architecture test of tb_processing_replica is
    type natural_array is array (natural range <>) of natural;
    constant TEST_INPUTS : natural_array := (0, 1, 65519, 65520, 65535);

    signal sample_data         : std_logic_vector(15 downto 0);
    signal sample_sequence_id  : std_logic_vector(15 downto 0);

    signal valid_offset_16     : std_logic;
    signal sequence_offset_16  : std_logic_vector(15 downto 0);
    signal data_offset_16      : std_logic_vector(15 downto 0);

    signal valid_offset_0      : std_logic;
    signal sequence_offset_0   : std_logic_vector(15 downto 0);
    signal data_offset_0       : std_logic_vector(15 downto 0);

    signal valid_offset_65535    : std_logic;
    signal sequence_offset_65535 : std_logic_vector(15 downto 0);
    signal data_offset_65535     : std_logic_vector(15 downto 0);

    function golden_result(
        sample_value : natural;
        offset_value : natural
    ) return natural is
        variable total : integer;
    begin
        total := integer(sample_value) + integer(offset_value);
        if total > 65535 then
            return 65535;
        else
            return total;
        end if;
    end function golden_result;

    procedure check_replica(
        constant offset_value : in natural;
        constant input_value  : in natural;
        constant sequence_id  : in std_logic_vector(15 downto 0);
        constant actual_valid : in std_logic;
        constant actual_seq   : in std_logic_vector(15 downto 0);
        constant actual_data  : in std_logic_vector(15 downto 0)
    ) is
        variable expected_data : std_logic_vector(15 downto 0);
    begin
        expected_data := std_logic_vector(
            to_unsigned(golden_result(input_value, offset_value), 16)
        );

        assert actual_valid = '1'
            report "CAL_OFFSET=" & integer'image(offset_value) &
                   ", input=" & integer'image(input_value) &
                   ", expected replica_valid='1', actual=" &
                   std_logic'image(actual_valid)
            severity error;

        assert actual_seq = sequence_id
            report "CAL_OFFSET=" & integer'image(offset_value) &
                   ", input=" & integer'image(input_value) &
                   ", expected sequence ID=" &
                   integer'image(to_integer(unsigned(sequence_id))) &
                   ", actual sequence ID=" &
                   integer'image(to_integer(unsigned(actual_seq)))
            severity error;

        assert actual_data = expected_data
            report "CAL_OFFSET=" & integer'image(offset_value) &
                   ", input=" & integer'image(input_value) &
                   ", expected result=" &
                   integer'image(golden_result(input_value, offset_value)) &
                   ", actual result=" &
                   integer'image(to_integer(unsigned(actual_data)))
            severity error;
    end procedure check_replica;
begin
    replica_offset_16 : entity work.processing_replica
        generic map (
            CAL_OFFSET => 16
        )
        port map (
            sample_data         => sample_data,
            sample_sequence_id  => sample_sequence_id,
            replica_valid       => valid_offset_16,
            replica_sequence_id => sequence_offset_16,
            replica_data        => data_offset_16
        );

    replica_offset_0 : entity work.processing_replica
        generic map (
            CAL_OFFSET => 0
        )
        port map (
            sample_data         => sample_data,
            sample_sequence_id  => sample_sequence_id,
            replica_valid       => valid_offset_0,
            replica_sequence_id => sequence_offset_0,
            replica_data        => data_offset_0
        );

    replica_offset_65535 : entity work.processing_replica
        generic map (
            CAL_OFFSET => 65535
        )
        port map (
            sample_data         => sample_data,
            sample_sequence_id  => sample_sequence_id,
            replica_valid       => valid_offset_65535,
            replica_sequence_id => sequence_offset_65535,
            replica_data        => data_offset_65535
        );

    stimulus : process
        variable sequence_value : natural;
    begin
        for test_index in TEST_INPUTS'range loop
            sequence_value := 100 + test_index;
            sample_data <= std_logic_vector(to_unsigned(TEST_INPUTS(test_index), 16));
            sample_sequence_id <= std_logic_vector(to_unsigned(sequence_value, 16));
            wait for 1 ns;

            check_replica(
                16, TEST_INPUTS(test_index), sample_sequence_id,
                valid_offset_16, sequence_offset_16, data_offset_16
            );
            check_replica(
                0, TEST_INPUTS(test_index), sample_sequence_id,
                valid_offset_0, sequence_offset_0, data_offset_0
            );
            check_replica(
                65535, TEST_INPUTS(test_index), sample_sequence_id,
                valid_offset_65535, sequence_offset_65535, data_offset_65535
            );
        end loop;

        report "PROCESSING REPLICA TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;

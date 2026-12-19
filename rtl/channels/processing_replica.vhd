library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity processing_replica is
    generic (
        CAL_OFFSET : natural range 0 to 65535 := 16
    );
    port (
        sample_data         : in  std_logic_vector(15 downto 0);
        sample_sequence_id  : in  std_logic_vector(15 downto 0);
        replica_valid       : out std_logic;
        replica_sequence_id : out std_logic_vector(15 downto 0);
        replica_data        : out std_logic_vector(15 downto 0)
    );
end entity processing_replica;

architecture combinational of processing_replica is
begin
    replica_valid       <= '1';
    replica_sequence_id <= sample_sequence_id;

    process (sample_data)
        variable extended_sum : unsigned(16 downto 0);
    begin
        extended_sum :=
            resize(unsigned(sample_data), extended_sum'length) +
            to_unsigned(CAL_OFFSET, extended_sum'length);

        if extended_sum(16) = '1' then
            replica_data <= x"FFFF";
        else
            replica_data <= std_logic_vector(extended_sum(15 downto 0));
        end if;
    end process;
end architecture combinational;

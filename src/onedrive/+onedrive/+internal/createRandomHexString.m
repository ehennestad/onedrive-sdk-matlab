function hexString = createRandomHexString()
% createRandomHexString - Create 32 random hexadecimal characters
%
%   hexString = onedrive.internal.createRandomHexString() returns the 32
%   hexadecimal digits of a version 4 UUID, which Java draws from a
%   cryptographically strong random number generator. 122 of the 128 bits
%   are random.

    hexString = erase(string(java.util.UUID.randomUUID()), "-");
end

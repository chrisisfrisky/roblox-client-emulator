HAS_AUX = {
    7,
    8,
    12,
    15,
    16,
    20,
    27,
    28,
    29,
    30,
    31,
    32,
    53,
    55,
    58,
    60,
    66,
    74,
    75,
    77,
    78,
    79,
    80,
    83,
    84,
    85,
    86,
    87,
    88,
    90,
    91,
    93,
    94,
}


class Reader:
    def __init__(self, data):
        self.d = data
        self.p = 0

    def u8(self):
        value = self.d[self.p]
        self.p += 1

        return value

    def var(self):
        result = shift = 0

        while True:
            byte = self.u8()
            result |= (byte & 127) << shift
            shift += 7

            if byte < 128:
                return result

    def take(self, count):
        chunk = self.d[self.p : self.p + count]

        if len(chunk) != count:
            raise ValueError("truncated")

        self.p += count
        return chunk

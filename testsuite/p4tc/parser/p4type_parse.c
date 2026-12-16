// SPDX-License-Identifier: GPL-2.0
/*
 * Parse template values with tc's own type table.
 *
 * Reads "type<TAB>token" lines on stdin and writes one verdict line per input:
 * "reject", or "accept<TAB>value<TAB>mask" with the bytes the parser wrote,
 * hex encoded. The bytes matter as much as the verdict, because a parser can
 * accept a token and store the wrong value.
 *
 * The token may carry the "value/mask" form a table key uses; the type's own
 * parse function splits it, exactly as tc does when it reads a key.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <linux/p4tc.h>

#include "p4_types.h"

/* A value is allocated at the key's width but written through the C container
 * the type stores it in: a bit8 value goes through a __u8 and a bool through a
 * __u32. Reserve a full container past the printed bytes so that write stays
 * inside the allocation.
 */
#define CONTAINER_BYTES 16

static void emit_hex(const unsigned char *bytes, size_t size)
{
	size_t i;

	for (i = 0; i < size; i++)
		printf("%02x", bytes[i]);
}

int main(void)
{
	char line[1024];

	register_p4_types();

	while (fgets(line, sizeof(line), stdin)) {
		struct p4_type_value val;
		struct p4_type_s *type;
		unsigned char *mask;
		unsigned char *value;
		char *separator;
		char *ptype;
		char *token;
		__u32 bitsz = 0;
		size_t bytesz;

		line[strcspn(line, "\n")] = 0;
		separator = strchr(line, '\t');
		if (!separator)
			continue;
		*separator = 0;
		ptype = line;
		token = separator + 1;

		type = get_p4type_byarg(ptype, &bitsz);
		if (!type) {
			printf("error\tunknown type\n");
			continue;
		}

		bytesz = (bitsz % 8) ? bitsz / 8 + 1 : bitsz / 8;
		value = calloc(1, bytesz + CONTAINER_BYTES);
		mask = calloc(1, bytesz + CONTAINER_BYTES);
		if (!value || !mask) {
			printf("error\tout of memory\n");
			free(value);
			free(mask);
			continue;
		}

		val.value = value;
		val.mask = mask;
		val.bitsz = bitsz ? bitsz : type->bitsz;
		if (!type->parse_p4t || type->parse_p4t(&val, token, 0) < 0) {
			printf("reject\n");
		} else {
			printf("accept\t");
			emit_hex(value, bytesz);
			printf("\t");
			emit_hex(mask, bytesz);
			printf("\n");
		}

		free(value);
		free(mask);
	}

	return 0;
}

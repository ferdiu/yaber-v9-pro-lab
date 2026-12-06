/*
 * Minimal securec.h shim for standalone kernel builds.
 *
 * OpenHarmony's dma-buf.c (and the vendor Wi-Fi tree) include Huawei's
 * bounds-checking "securec" library, which lives in a separate OH repo
 * (third_party_bounds_checking_function) and is wired in by the OH build
 * framework we don't use. Only memset_s()/memcpy_s() are actually needed
 * by the built-in code; provide them as inlines over the kernel's own
 * fortified helpers. Copied into drivers/dma-buf/ by build-kernel.sh.
 */
#ifndef __SECUREC_SHIM_H
#define __SECUREC_SHIM_H

#include <linux/string.h>
#include <linux/errno.h>

typedef int errno_t;

#ifndef EOK
#define EOK 0
#endif

static inline errno_t memset_s(void *dest, size_t destsz, int ch, size_t count)
{
	if (!dest || count > destsz)
		return EINVAL;
	memset(dest, ch, count);
	return 0;
}

static inline errno_t memcpy_s(void *dest, size_t destsz,
			       const void *src, size_t count)
{
	if (!dest || !src || count > destsz)
		return EINVAL;
	memcpy(dest, src, count);
	return 0;
}

#endif /* __SECUREC_SHIM_H */

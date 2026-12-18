#pragma once
#include <stdint.h>
#include <stddef.h>
#include <string>
namespace native_platform {
void load_bundle_links(const std::string &mainpath);
std::string resolve_bundle_link(const std::string &path);
void *anonymous_mapping(uint64_t length,int prot);
void install();
int guest_error(int n);
bool private_directory(const wchar_t *path);
bool owner_only(const wchar_t *path);
int64_t link_target(const char *p, char *buffer, size_t cap);
int unmap_view(uint64_t address, uint64_t length);
}

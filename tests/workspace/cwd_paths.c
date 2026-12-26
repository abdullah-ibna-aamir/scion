/* Ordinary editor workspace regression: a synthetic, uniquely named folder
 * within the explicitly supplied disposable parent. Never opens or changes
 * any pre-existing document, never reads process environment variables. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int checks, fails;
#define CHECK(name, cond) do { ++checks; errno = 0; if (!(cond)) { \
    ++fails; printf("FAIL %s errno=%d\n", (name), errno); \
} else printf("PASS %s\n", (name)); } while (0)

static int exact_read(int fd, const char *want) {
    char b[128]; size_t n = strlen(want);
    ssize_t got = read(fd, b, sizeof b);
    return got == (ssize_t)n && memcmp(b, want, n) == 0 && read(fd, b, 1) == 0;
}
static int suffix(const char *path, const char *name) {
    size_t a = strlen(path), b = strlen(name);
    return a > b && path[a-b-1] == '/' && strcmp(path+a-b, name) == 0;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "Usage: cwd_paths <disposable test parent directory>\n");
        return 2;
    }
    char base[4096], root[4096], sub[4096], abs[4096], tiny[1];
    char name[96];
    const char *folder = "child dir";
    const char *draft = "draft caf\303\251.txt";
    const char *saved = "saved caf\303\251.txt";
    const char *data = "synthetic workspace contents\n";
    snprintf(name, sizeof name, "scion workspace %d caf\303\251", (int)getpid());
    int parent = -1, top = -1, fd = -1;
    int created = 0, child_created = 0, draft_created = 0, saved_created = 0;

    CHECK("enter-disposable-parent", chdir(argv[1]) == 0);
    if (fails) return 1;
    CHECK("parent-cwd-absolute", getcwd(base, sizeof base) == base && base[0] == '/');
    if (fails) return 1;
    parent = open(".", O_RDONLY | O_DIRECTORY);
    CHECK("parent-directory-handle", parent >= 0);
    if (parent < 0) return 1;
    CHECK("unique-workspace-created", (created = mkdir(name, 0700) == 0));
    if (!created) goto cleanup;
    CHECK("enter-unicode-workspace", chdir(name) == 0);
    if (fails) goto cleanup;
    CHECK("cwd-unicode-and-space", getcwd(root, sizeof root) == root && suffix(root,name));
    if (fails) goto cleanup;
    CHECK("cwd-dot-canonical", realpath(".", abs) == abs && !strcmp(abs, root));
    CHECK("cwd-buffer-too-small", getcwd(tiny, sizeof tiny) == NULL && errno == ERANGE);
    CHECK("cwd-buffer-zero-size", getcwd(tiny, 0) == NULL && errno == EINVAL);
    char *allocated = getcwd(NULL, 0);
    CHECK("cwd-auto-allocated", allocated != NULL && strcmp(allocated,root) == 0);
    free(allocated);
#ifdef __APPLE__
    /* Darwin ignores the size argument for NULL buffer; glibc doesn't. */
    allocated = getcwd(NULL, 1);
    CHECK("cwd-darwin-size-ignored", allocated != NULL && strcmp(allocated,root) == 0);
    free(allocated);
#endif
    top = open(".", O_RDONLY | O_DIRECTORY);
    CHECK("workspace-directory-handle", top >= 0);
    if (top < 0) goto cleanup;
    CHECK("create-child-with-space", (child_created = mkdir(folder, 0700) == 0));
    if (!child_created) goto cleanup;
    fd = open(draft, O_WRONLY | O_CREAT | O_EXCL, 0600);
    draft_created = fd >= 0;
    CHECK("relative-utf8-draft-open", draft_created);
    if (fd < 0) goto cleanup;
    CHECK("write-exact-document", write(fd, data, strlen(data)) == (ssize_t)strlen(data));
    struct stat sb;
    CHECK("draft-size-via-fstat", fstat(fd,&sb) == 0 && sb.st_size == (off_t)strlen(data));
    close(fd); fd = -1;

    int renamed = 0;
    CHECK("rename-saved-document", (renamed = rename(draft,saved) == 0));
    if (!renamed) goto cleanup;
    draft_created = 0; saved_created = 1;
    CHECK("renamed-source-enoent", stat(draft,&sb) == -1 && errno == ENOENT);
    CHECK("saved-relative-stat", stat(saved,&sb) == 0 && S_ISREG(sb.st_mode) && sb.st_size == (off_t)strlen(data));
    fd = open(saved,O_RDONLY);
    CHECK("reopen-relative-saved", fd >= 0 && exact_read(fd,data));
    if (fd >= 0) close(fd);
    fd = -1;
    CHECK("chdir-relative-missing", chdir("synthetic nonexistent folder") == -1 && errno == ENOENT);
    CHECK("failed-chdir-keeps-cwd", getcwd(abs,sizeof abs) == abs && !strcmp(abs,root));
    int entered_child = 0;
    CHECK("enter-child-relative", (entered_child = chdir(folder) == 0));
    if (!entered_child) goto cleanup;
    CHECK("child-cwd", getcwd(sub,sizeof sub) == sub && suffix(sub,folder));
    CHECK("child-canonical-parent", realpath("..",abs) == abs && !strcmp(abs,root));
    CHECK("child-does-not-see-parent-file", stat(saved,&sb) == -1 && errno == ENOENT);
    fd = openat(top,saved,O_RDONLY);
    CHECK("openat-retains-parent", fd >= 0 && exact_read(fd,data));
    if (fd >= 0) close(fd);
    fd = -1;
    CHECK("fstatat-retains-parent", fstatat(top,saved,&sb,0) == 0 && sb.st_size == (off_t)strlen(data));
    CHECK("restore-directory-handle", fchdir(top) == 0);
    CHECK("restored-cwd-absolute", getcwd(abs,sizeof abs) == abs && !strcmp(root,abs));

cleanup:
    if (fd >= 0) close(fd);
    if (top >= 0) {
        if (fchdir(top) == 0) {
            if (draft_created) CHECK("cleanup-own-draft", unlink(draft) == 0);
            if (saved_created) CHECK("cleanup-own-save", unlink(saved) == 0);
            if (child_created) CHECK("cleanup-own-child", rmdir(folder) == 0);
        } else { ++fails; fprintf(stderr,"cleanup restore failed; test directory left intact\n"); }
        close(top);
    }
    if (parent >= 0) {
        int restored = 0;
        CHECK("restore-disposable-parent", (restored = fchdir(parent) == 0));
        if (created && restored) CHECK("remove-own-workspace", rmdir(name) == 0);
        close(parent);
    }
    printf("WORKSPACE: %d/%d passed%s\n",checks-fails,checks,fails ? " (some test files may remain)" : "");
    return fails ? 1 : 0;
}

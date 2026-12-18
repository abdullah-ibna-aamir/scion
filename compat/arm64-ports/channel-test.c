#include "channel-fixture.inc"
#include "ool-test.inc"
static int child(const char *service, int discard) {
    mach_port_t task = mach_task_self(), server, reply = mig_get_reply_port();
    CHECK(MACH_PORT_VALID(reply) && !bootstrap_look_up(bootstrap_port, service, &server));
    TransferReceipt in = {0};
    mach_msg_header_t *h = &in.data.h;
    *h = (mach_msg_header_t){
        .msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND, MACH_MSG_TYPE_MAKE_SEND_ONCE),
        .msgh_remote_port=server, .msgh_local_port=reply, .msgh_size=sizeof(*h), .msgh_id=requestID };
    CHECK(!mach_msg(h, sendFlags | receiveFlags, sizeof(*h), sizeof(in), reply, timeout, 0));
    CHECK(h->msgh_id == mixedID && h->msgh_size == sizeof(Transfer) && MACH_MSGH_BITS_IS_COMPLEX(h->msgh_bits));
    CHECK(in.audit.msgh_audit.val[5] == (uint32_t)getppid() && in.data.body.msgh_descriptor_count == 3);
    CHECK(in.data.ports[1].type == MACH_MSG_PORT_DESCRIPTOR &&
          in.data.ports[1].disposition == MACH_MSG_TYPE_PORT_RECEIVE);
    mach_port_t a = in.data.ports[1].name;
    mach_port_type_t type;
    CHECK(MACH_PORT_VALID(a) && !mach_port_type(task, a, &type) && (type & MACH_PORT_TYPE_RECEIVE));
    mach_port_status_t status = {0};
    for (int attempt = 0; attempt < 100; ++attempt) {
        mach_msg_type_number_t words = MACH_PORT_RECEIVE_STATUS_COUNT;
        CHECK(!mach_port_get_attributes(task, a, MACH_PORT_RECEIVE_STATUS, (int *)&status, &words));
        CHECK(status.mps_qlimit == 1024);
        if (status.mps_msgcount == 3) break;
        usleep(10000);
    }
    CHECK(status.mps_msgcount == 3);
    CHECK(!use_entry(in.data.ports[0], 0x31) && !use_entry(in.data.ports[2], 0x62));

    // A's first message carried a local MAKE_SEND right. After migration
    // it must refer back to the parent's B, never a guessed child name.
    HelloReceipt hello = {0};
    CHECK(mach_msg(&hello.h, receiveFlags | MACH_RCV_LARGE, 0, sizeof(hello.h), a, timeout, 0)
          == MACH_RCV_TOO_LARGE);
    CHECK(hello.h.msgh_size == sizeof(hello.h));
    CHECK(!receive(a, &hello.h, sizeof(hello)));
    CHECK(hello.h.msgh_size == sizeof(hello.h) && hello.h.msgh_id == helloID);
    CHECK(hello.audit.msgh_audit.val[5] == (uint32_t)getppid());
    CHECK(MACH_MSGH_BITS_REMOTE(hello.h.msgh_bits) == MACH_MSG_TYPE_PORT_SEND);
    mach_port_t b = hello.h.msgh_remote_port;
    CHECK(MACH_PORT_VALID(b) && b != a && !mach_port_type(task, b, &type));
    CHECK((type & MACH_PORT_TYPE_SEND) && !(type & MACH_PORT_TYPE_RECEIVE));
    PendingReceipt pending = {0};
    if (discard) {
        CHECK(receive(a, &pending.data.h, sizeof(mach_msg_header_t)) == MACH_RCV_TOO_LARGE);
    } else {
        CHECK(!receive(a, &pending.data.h, sizeof(pending)));
        CHECK(pending.data.h.msgh_id == memoryID && pending.data.h.msgh_size == sizeof(Pending));
        CHECK(MACH_MSGH_BITS_IS_COMPLEX(pending.data.h.msgh_bits) && pending.data.body.msgh_descriptor_count == 1);
        CHECK(pending.audit.msgh_audit.val[5] == (uint32_t)getppid());
        CHECK(!use_entry(pending.data.port, 0x93));
    }
    CHECK(!expect_inline(a, getppid(), pendingID));
    CHECK(!send_inline(b, MACH_MSG_TYPE_COPY_SEND, replyID));
    CHECK(!expect_inline(a, getppid(), liveID));
    // The channel is live now. This new grant did not exist when the
    // receiving right migrated, and cannot come from the initial queue.
    PendingReceipt live = {0};
    CHECK(!receive(a, &live.data.h, sizeof(live)));
    CHECK(live.data.h.msgh_id == grantID && live.data.h.msgh_size == sizeof(Pending));
    CHECK(MACH_MSGH_BITS_IS_COMPLEX(live.data.h.msgh_bits) && live.data.body.msgh_descriptor_count == 1);
    CHECK(live.audit.msgh_audit.val[5] == (uint32_t)getppid());
    CHECK(!use_entry(live.data.port, 0xbb));
    // Export only this fixture child's own identity. Keep the child alive
    // until the parent has verified the identity and dropped its reference.
    Pending identity = {
        .h={.msgh_bits=MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0),
            .msgh_remote_port=b, .msgh_size=sizeof(identity), .msgh_id=peerTaskID},
        .body={1}, .port=desc(task, MACH_MSG_TYPE_MOVE_SEND) };
    CHECK(!submit(&identity.h));
    CHECK(!expect_inline(a, getppid(), checkedID));
    CHECK(!receive_ool(a, getppid(), discard));
    CHECK(!send_ool(b, discard));
    // Hand the parent exactly one send right to an independent callback.
    mach_port_t callback=0;
    mach_port_options_t cbOptions={.flags=MPO_INSERT_SEND_RIGHT|MPO_QLIMIT,.mpl.mpl_qlimit=1024};
    CHECK(!mach_port_construct(task,&cbOptions,0,&callback));
    Pending announcement={
        .h={.msgh_bits=MACH_MSGH_BITS_COMPLEX|MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,0),
            .msgh_remote_port=b,.msgh_size=sizeof(announcement),.msgh_id=1901},
        .body={1},.port=desc(callback,MACH_MSG_TYPE_MOVE_SEND)};
    announcement.port.pad2=0x5352;
    CHECK(submit(&announcement.h)==MACH_SEND_INVALID_TYPE);
    announcement.port.pad2=0;
    CHECK(!submit(&announcement.h));
    CHECK(!mach_port_type(task,callback,&type) && (type&MACH_PORT_TYPE_RECEIVE) && !(type&MACH_PORT_TYPE_SEND));
    CHECK(submit(&announcement.h)==MACH_SEND_INVALID_RIGHT);
    HelloReceipt cbHello={0};
    CHECK(!receive(callback,&cbHello.h,sizeof(cbHello)));
    CHECK(cbHello.h.msgh_id==1903 && cbHello.audit.msgh_audit.val[5]==(uint32_t)getppid());
    CHECK(MACH_MSGH_BITS_REMOTE(cbHello.h.msgh_bits)==MACH_MSG_TYPE_PORT_SEND);
    mach_port_t cbReply=cbHello.h.msgh_remote_port;
    CHECK(MACH_PORT_VALID(cbReply) && cbReply!=callback && cbReply!=b);
    CHECK(!send_inline(cbReply,MACH_MSG_TYPE_COPY_SEND,1904));
    CHECK(!expect_inline(callback,getppid(),1902));
    CHECK(!receive_ool(callback,getppid(),discard));
    CHECK(!send_ool(cbReply,discard));
    CHECK(!expect_inline(callback,getppid(),1905));
    CHECK(!mach_port_deallocate(task,cbReply));
    CHECK(!mach_port_destroy(task,callback));
    CHECK(mach_task_self() == task && MACH_PORT_VALID(task));
    CHECK(!send_inline(b, MACH_MSG_TYPE_MOVE_SEND, doneID));
    CHECK(!mach_port_destroy(task, a));
    mig_put_reply_port(reply);
    mig_dealloc_reply_port(reply);
    return 0;
}

static int exchange(char *path, int discard) {
    char name[96];
    snprintf(name, sizeof(name), "org.scion.channel.%d.%d", discard, getpid());
    mach_port_t task = mach_task_self(), service, a, b, guarded;
    CHECK(!bootstrap_check_in(bootstrap_port, name, &service));
    char *args[] = { path, name, discard ? "drop" : "read", NULL };
    pid_t peer;
    CHECK(!posix_spawn(&peer, path, NULL, NULL, args, NULL));
    HelloReceipt request = {0};
    CHECK(!receive(service, &request.h, sizeof(request)));
    CHECK(request.h.msgh_id == requestID && request.audit.msgh_audit.val[5] == (uint32_t)peer);
    mach_port_t dest = request.h.msgh_remote_port;
    CHECK(MACH_PORT_VALID(dest));
    mach_port_options_t opts = { .flags=MPO_QLIMIT | MPO_INSERT_SEND_RIGHT, .mpl.mpl_qlimit=1024 };
    CHECK(!mach_port_construct(task, &opts, 0, &a));
    opts.flags = MPO_QLIMIT;
    CHECK(!mach_port_construct(task, &opts, 0, &b));
    opts.flags = MPO_CONTEXT_AS_GUARD | MPO_INSERT_SEND_RIGHT;
    CHECK(!mach_port_construct(task, &opts, 0x789, &guarded));
    mach_port_t entries[3];
    mach_vm_address_t views[3] = {0};
    for (int i = 0; i < 3; ++i) CHECK(!new_entry(&entries[i], &views[i], 0x31 * (i + 1)));

    mach_msg_header_t hello = {
        .msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, MACH_MSG_TYPE_MAKE_SEND),
        .msgh_remote_port=a, .msgh_local_port=b, .msgh_size=sizeof(hello), .msgh_id=helloID };
    CHECK(!submit(&hello));
    Pending pending = {
        .h={.msgh_bits=MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0),
            .msgh_remote_port=a, .msgh_size=sizeof(pending), .msgh_id=memoryID},
        .body={1}, .port=desc(entries[2], MACH_MSG_TYPE_MOVE_SEND) };
    CHECK(!submit(&pending.h) && !send_inline(a, MACH_MSG_TYPE_COPY_SEND, pendingID));
    Transfer transfer = {
        .h={.msgh_bits=MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_MOVE_SEND_ONCE, 0),
            .msgh_remote_port=dest, .msgh_size=sizeof(transfer), .msgh_id=mixedID},
        .body={3}, .ports={desc(entries[0], MACH_MSG_TYPE_MOVE_SEND), desc(a, MACH_MSG_TYPE_MOVE_RECEIVE),
                          desc(entries[1], MACH_MSG_TYPE_MOVE_SEND)} };
    // Each rejected batch must leave the reply, queued messages and
    // all previously validated rights intact for the valid transaction.
    Transfer rejected = transfer;
    rejected.ports[2] = desc(b, MACH_MSG_TYPE_MOVE_RECEIVE);
    CHECK(submit(&rejected.h) == MACH_SEND_INVALID_TYPE);
    rejected = transfer;
    rejected.ports[1] = desc(guarded, MACH_MSG_TYPE_MOVE_RECEIVE);
    CHECK(submit(&rejected.h) == MACH_SEND_INVALID_RIGHT);
    rejected.ports[1] = desc(MACH_PORT_DEAD, MACH_MSG_TYPE_MOVE_RECEIVE);
    CHECK(submit(&rejected.h) == MACH_SEND_INVALID_RIGHT);
    CHECK(!mach_port_destruct(task, guarded, -1, 0x789));
    CHECK(!submit(&transfer.h));
    mach_port_type_t type;
    CHECK(!mach_port_type(task, a, &type) && (type & MACH_PORT_TYPE_SEND) && !(type & MACH_PORT_TYPE_RECEIVE));
    CHECK(!mach_port_type(task, b, &type) && (type & MACH_PORT_TYPE_RECEIVE));
    CHECK(!expect_inline(b, peer, replyID));
    for (int i = 0; i < 3; ++i) {
        mach_vm_address_t extra = 0;
        CHECK(map_entry(entries[i], &extra) == KERN_INVALID_NAME);
        volatile unsigned char *bytes = (volatile unsigned char *)views[i];
        CHECK(bytes[page] == ((discard && i == 2) ? 0 : 0x31 * (i + 1) + 2));
        CHECK(!mach_vm_deallocate(task, views[i], span));
    }
    CHECK(!send_inline(a, MACH_MSG_TYPE_COPY_SEND, liveID));
    mach_port_t grant;
    mach_vm_address_t view = 0, extra = 0;
    CHECK(!new_entry(&grant, &view, 0xbb));
    Pending live = {
        .h={.msgh_bits=MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0),
            .msgh_remote_port=a, .msgh_size=sizeof(live), .msgh_id=grantID},
        .body={1}, .port=desc(grant, discard ? MACH_MSG_TYPE_COPY_SEND : MACH_MSG_TYPE_MOVE_SEND) };
    CHECK(!submit(&live.h));
    PendingReceipt identity = {0};
    CHECK(!receive(b, &identity.data.h, sizeof(identity)));
    CHECK(identity.data.h.msgh_id == peerTaskID && identity.data.h.msgh_size == sizeof(Pending));
    CHECK(identity.audit.msgh_audit.val[5] == (uint32_t)peer);
    CHECK(MACH_MSGH_BITS_IS_COMPLEX(identity.data.h.msgh_bits) && identity.data.body.msgh_descriptor_count == 1);
    CHECK(identity.data.port.type == MACH_MSG_PORT_DESCRIPTOR && identity.data.port.disposition == MACH_MSG_TYPE_PORT_SEND);
    mach_port_t nameRight = identity.data.port.name;
    CHECK(MACH_PORT_VALID(nameRight) && nameRight != task);
    CHECK(!mach_port_type(task, nameRight, &type) && (type & MACH_PORT_TYPE_SEND) && !(type & MACH_PORT_TYPE_RECEIVE));
    int pid = 0;
    CHECK(!pid_for_task(nameRight, &pid) && pid == peer);
    mach_task_basic_info_data_t basic = {0};
    mach_msg_type_number_t words = MACH_TASK_BASIC_INFO_COUNT;
    CHECK(task_info(nameRight, MACH_TASK_BASIC_INFO, (task_info_t)&basic, &words) != KERN_SUCCESS);
    CHECK(!mach_port_deallocate(task, nameRight));
    CHECK(mach_port_deallocate(task, nameRight) != KERN_SUCCESS);
    CHECK(!send_inline(a, MACH_MSG_TYPE_COPY_SEND, checkedID));
    CHECK(!send_ool(a, discard));
    CHECK(!receive_ool(b, peer, discard));
    PendingReceipt announcement={0};
    CHECK(mach_msg(&announcement.data.h,receiveFlags|MACH_RCV_LARGE,0,sizeof(mach_msg_header_t),b,timeout,0)
           ==MACH_RCV_TOO_LARGE);
    CHECK(!receive(b,&announcement.data.h,sizeof(announcement)));
    CHECK(announcement.data.h.msgh_id==1901 && announcement.data.body.msgh_descriptor_count==1);
    CHECK(announcement.audit.msgh_audit.val[5]==(uint32_t)peer);
    CHECK(announcement.data.port.disposition==MACH_MSG_TYPE_PORT_SEND && !announcement.data.port.pad2);
    mach_port_t callback=announcement.data.port.name;
    CHECK(callback!=a && callback!=b && (callback>>28)==5);
    CHECK(!mach_port_type(task,callback,&type) && (type&MACH_PORT_TYPE_SEND) && !(type&MACH_PORT_TYPE_RECEIVE));
    mach_port_t cbReply=0;
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&cbReply));
    mach_msg_header_t cbHello={.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,MACH_MSG_TYPE_MAKE_SEND),
        .msgh_remote_port=callback,.msgh_local_port=cbReply,.msgh_size=sizeof(cbHello),.msgh_id=1903};
    CHECK(!submit(&cbHello));
    CHECK(submit(&cbHello)==MACH_SEND_INVALID_REPLY);
    CHECK(!expect_inline(cbReply,peer,1904));
    CHECK(!send_inline(callback,MACH_MSG_TYPE_COPY_SEND,1902));
    CHECK(!send_ool(callback,discard));
    CHECK(!receive_ool(cbReply,peer,discard));
    CHECK(!send_inline(callback,MACH_MSG_TYPE_COPY_SEND,1905));
    CHECK(!mach_port_destroy(task,cbReply));
    CHECK(!mach_port_deallocate(task,callback));
    CHECK(!expect_inline(b, peer, doneID));
    CHECK(((volatile unsigned char *)view)[page] == 0xbd);
    if (discard) {
        CHECK(!map_entry(grant, &extra) && ((volatile unsigned char *)extra)[page] == 0xbd);
        CHECK(!mach_vm_deallocate(task, extra, span) && !mach_port_deallocate(task, grant));
    } else CHECK(map_entry(grant, &extra) == KERN_INVALID_NAME);
    CHECK(!mach_vm_deallocate(task, view, span));
    int status = -1;
    CHECK(waitpid(peer, &status, 0) == peer && !status);
    CHECK(!mach_port_deallocate(task, a) && !mach_port_destroy(task, b) && !mach_port_destroy(task, service));
    return 0;
}
int main(int argc, char **argv) {
    if (argc == 3) return child(argv[1], !strcmp(argv[2], "drop"));
    CHECK(argc == 1 && !local_ool() && !exchange(argv[0], 0) && !exchange(argv[0], 1));
    puts("CHANNEL OK: receive move, queued and live grants, discard, OOL and child task identity");
    return 0;
}

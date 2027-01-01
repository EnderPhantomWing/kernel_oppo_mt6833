#ifndef __REKERNEL_H
#define __REKERNEL_H

#include <linux/types.h>
#include <linux/cgroup.h>
#include <linux/freezer.h>
#include <linux/sched/signal.h>
#include <uapi/linux/android/binder.h>

enum report_type {
	REKERNEL_REPORT_BINDER,
	REKERNEL_REPORT_SIGNAL,
#ifdef CONFIG_REKERNEL_NETWORK
	REKERNEL_REPORT_NETWORK,
#endif /* CONFIG_REKERNEL_NETWORK */
};
enum binder_type {
	REKERNEL_BINDER_REPLY,
	REKERNEL_BINDER_TRANSACTION,
	REKERNEL_BINDER_OVERFLOW,
};

static inline bool jobctl_frozen(struct task_struct* task) {
	return ((task->jobctl & JOBCTL_TRAP_FREEZE) != 0);
}
static inline bool frozen_task_group(struct task_struct* task) {
	/*
	 * Both the cgroup v2 freezer (JOBCTL_TRAP_FREEZE / task->frozen, this
	 * tree carries the v5.2 backport) and the legacy v1 / PM freezer
	 * (cgroup_freezing()) are covered here.
	 */
	return (jobctl_frozen(task) || cgroup_task_frozen(task) ||
		cgroup_freezing(task));
}

extern void rekernel_report(int reporttype, int type, pid_t src_pid, struct task_struct* src, pid_t dst_pid, struct task_struct* dst, bool oneway, struct binder_transaction_data* tr);
extern void binder_reply_handler(pid_t src_pid, struct task_struct* src, pid_t dst_pid, struct task_struct* dst, bool oneway, struct binder_transaction_data* tr);
extern void binder_trans_handler(pid_t src_pid, struct task_struct* src, pid_t dst_pid, struct task_struct* dst, bool oneway, struct binder_transaction_data* tr);
extern void binder_overflow_handler(pid_t src_pid, struct task_struct* src, pid_t dst_pid, struct task_struct* dst, bool oneway, struct binder_transaction_data* tr);

#endif /* __REKERNEL_H */

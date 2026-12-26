/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * The messengers of the legacy (not __OBJC2__) runtime for 32-bit PowerPC: the counterpart of
 * objc-msg-i386.S, with the same entry points and the same contract with the C++ side
 * (lookUpImpOrForward, the method cache of objc-cache-old.mm, the restartable ranges).
 *
 * The register use and the layout of the marg_list of objc_msgSendv and _objc_msgForward follow the ppc
 * messengers of objc4-371.2 (Mac OS X 10.5, APSL), which this file was written beside.
 *
 * Darwin ppc calling convention: integer arguments in r3-r10, floating point in f1-f13, a 24 byte
 * linkage area at the stack pointer (the return address is saved at 8(r1)), struct returns by address
 * in r3 (so the receiver is r4 and the selector r5).
 *
 * Registers: r0, r2, r11, r12 and ctr are free for the messengers. The out of band flag that tells
 * _objc_msgForward_impcache whether the call returns a struct is r11 (nonzero for struct returns).
 */

#if defined(__ppc__)

// Layout of a class
	.set	CLS_ISA, 0
	.set	CLS_CACHE, 32
// Method descriptor
	.set	METHOD_NAME, 0
	.set	METHOD_IMP, 8
// Cache header
	.set	CACHE_MASK, 0
	.set	CACHE_BUCKETS, 8

// lookUpImpOrForward(obj, sel, cls, LOOKUP_INITIALIZE | LOOKUP_RESOLVER)
	.set	LOOKUP_BEHAVIOR, 3

// the frame of the slow path: linkage area, outgoing parameter area, saved r3-r10 and f1-f13
	.set	SLOW_FRAME, 192
	.set	SLOW_GPR, 56
	.set	SLOW_FPR, 88

	.data

// _objc_restartableRanges is used by method dispatch to get the critical regions for which method
// caches cannot be garbage collected. The location is a 64-bit value: big endian, so high word first.
	.macro	RestartableEntry
	.long	0
	.long	$0
	.short	$1 - $0
	.short	0xffff
	.long	0
	.endmacro

	.align	4
	.private_extern	_objc_restartableRanges
_objc_restartableRanges:
	RestartableEntry	__cache_getImp, LGetImpExit
	RestartableEntry	__cache_getMethod, LGetMethodExit
	RestartableEntry	_objc_msgSend, LMsgSendExit
	RestartableEntry	_objc_msgSend_stret, LMsgSendStretExit
	RestartableEntry	_objc_msgSendSuper, LMsgSendSuperExit
	RestartableEntry	_objc_msgSendSuper_stret, LMsgSendSuperStretExit
	.space	16*16

	.macro	ENTRY
	.text
	.globl	$0
	.align	5
$0:
	.endmacro

	.macro	STATIC_ENTRY
	.text
	.private_extern	$0
	.align	5
$0:
	.endmacro

// CacheLookup selector-register, hit-label, miss-label
// In:  r12 = class, $0 = selector.   Out (hit): r12 = Method. Clobbers r0, r2, r11, r12, ctr.
// (r0 cannot be the base register of a load, so it only holds data.)
	.macro	CacheLookup
	lwz	r11, CLS_CACHE(r12)		; cache = class->cache
	lwz	r12, CACHE_MASK(r11)		; mask
	slwi	r12, r12, 2			; mask scaled to a byte offset
	mtctr	r12
	addi	r11, r11, CACHE_BUCKETS		; &cache->buckets[0]
	rlwinm	r2, $0, 0, 0, 29		; selector without the low bits ...
	and	r2, r2, r12			; ... is selector>>2 & mask, scaled by 4
1:
	lwzx	r12, r11, r2			; meth = cache->buckets[index]
	cmplwi	r12, 0
	beq	$2				; end of bucket: miss
	lwz	r0, METHOD_NAME(r12)
	cmplw	r0, $0
	beq	$1				; name matches: hit
	addi	r2, r2, 4			; next bucket ...
	mfctr	r0
	and	r2, r2, r0			; ... wrapping around
	b	1b
	.endmacro

// SlowLookup obj-register, selector-register (the class is in r12)
// Calls lookUpImpOrForward and leaves the implementation in r12, with all argument registers
// and the link register as they were.
	.macro	SlowLookup
	mflr	r0
	stw	r0, 8(r1)
	stwu	r1, -SLOW_FRAME(r1)
	stw	r3, SLOW_GPR+0(r1)
	stw	r4, SLOW_GPR+4(r1)
	stw	r5, SLOW_GPR+8(r1)
	stw	r6, SLOW_GPR+12(r1)
	stw	r7, SLOW_GPR+16(r1)
	stw	r8, SLOW_GPR+20(r1)
	stw	r9, SLOW_GPR+24(r1)
	stw	r10, SLOW_GPR+28(r1)
	stfd	f1, SLOW_FPR+0(r1)
	stfd	f2, SLOW_FPR+8(r1)
	stfd	f3, SLOW_FPR+16(r1)
	stfd	f4, SLOW_FPR+24(r1)
	stfd	f5, SLOW_FPR+32(r1)
	stfd	f6, SLOW_FPR+40(r1)
	stfd	f7, SLOW_FPR+48(r1)
	stfd	f8, SLOW_FPR+56(r1)
	stfd	f9, SLOW_FPR+64(r1)
	stfd	f10, SLOW_FPR+72(r1)
	stfd	f11, SLOW_FPR+80(r1)
	stfd	f12, SLOW_FPR+88(r1)
	stfd	f13, SLOW_FPR+96(r1)
	mr	r3, $0
	mr	r4, $1
	mr	r5, r12
	li	r6, LOOKUP_BEHAVIOR
	bl	_lookUpImpOrForward
	mr	r12, r3
	lwz	r3, SLOW_GPR+0(r1)
	lwz	r4, SLOW_GPR+4(r1)
	lwz	r5, SLOW_GPR+8(r1)
	lwz	r6, SLOW_GPR+12(r1)
	lwz	r7, SLOW_GPR+16(r1)
	lwz	r8, SLOW_GPR+20(r1)
	lwz	r9, SLOW_GPR+24(r1)
	lwz	r10, SLOW_GPR+28(r1)
	lfd	f1, SLOW_FPR+0(r1)
	lfd	f2, SLOW_FPR+8(r1)
	lfd	f3, SLOW_FPR+16(r1)
	lfd	f4, SLOW_FPR+24(r1)
	lfd	f5, SLOW_FPR+32(r1)
	lfd	f6, SLOW_FPR+40(r1)
	lfd	f7, SLOW_FPR+48(r1)
	lfd	f8, SLOW_FPR+56(r1)
	lfd	f9, SLOW_FPR+64(r1)
	lfd	f10, SLOW_FPR+72(r1)
	lfd	f11, SLOW_FPR+80(r1)
	lfd	f12, SLOW_FPR+88(r1)
	lfd	f13, SLOW_FPR+96(r1)
	lwz	r0, SLOW_FRAME+8(r1)
	addi	r1, r1, SLOW_FRAME
	mtlr	r0
	.endmacro

/********************************************************************
 * Method _cache_getMethod(Class cls, SEL sel, IMP msgForward_internal_imp)
 * Returns the method triplet, or 1 if the entry is _objc_msgForward_impcache, or NULL if not cached.
 ********************************************************************/
	STATIC_ENTRY	__cache_getMethod
	mr	r12, r3
	CacheLookup	r4, LGetMethodHit, LGetMethodMiss
LGetMethodHit:
	lwz	r0, METHOD_IMP(r12)
	cmplw	r0, r5
	beq	LGetMethodForward
	mr	r3, r12
	blr
LGetMethodForward:
	li	r3, 1
	blr
LGetMethodMiss:
	li	r3, 0
	blr
LGetMethodExit:

/********************************************************************
 * IMP _cache_getImp(Class cls, SEL sel)
 ********************************************************************/
	STATIC_ENTRY	__cache_getImp
	mr	r12, r3
	CacheLookup	r4, LGetImpHit, LGetImpMiss
LGetImpHit:
	lwz	r3, METHOD_IMP(r12)
	blr
LGetImpMiss:
	li	r3, 0
	blr
LGetImpExit:

/********************************************************************
 * id objc_msgSend(id self, SEL _cmd, ...)
 ********************************************************************/
	ENTRY	_objc_msgSend
	cmplwi	r3, 0
	beq	LMsgSendNil
	lwz	r12, CLS_ISA(r3)
	CacheLookup	r4, LMsgSendHit, LMsgSendMiss
LMsgSendHit:
	lwz	r12, METHOD_IMP(r12)
	mtctr	r12
	li	r11, 0				; not a struct return, for msgForward_impcache
	bctr
LMsgSendMiss:
	lwz	r12, CLS_ISA(r3)
	SlowLookup	r3, r4
	mtctr	r12
	li	r11, 0
	bctr
LMsgSendNil:
	// a message to nil returns zero in every register that can hold a result
	li	r3, 0
	li	r4, 0
	stw	r3, -8(r1)
	stw	r3, -4(r1)
	lfd	f1, -8(r1)
	blr
LMsgSendExit:

	ENTRY	_objc_msgSend_fpret
	b	_objc_msgSend

/********************************************************************
 * id objc_msgSendSuper(struct objc_super *super, SEL _cmd, ...)
 ********************************************************************/
	ENTRY	_objc_msgSendSuper
	lwz	r12, 4(r3)			; super->class
	CacheLookup	r4, LMsgSendSuperHit, LMsgSendSuperMiss
LMsgSendSuperHit:
	lwz	r12, METHOD_IMP(r12)
	lwz	r3, 0(r3)			; the receiver replaces the super structure
	mtctr	r12
	li	r11, 0
	bctr
LMsgSendSuperMiss:
	lwz	r12, 4(r3)
	lwz	r3, 0(r3)			; receiver (the lookup and then the call take it as the first argument)
	SlowLookup	r3, r4
	mtctr	r12
	li	r11, 0
	bctr
LMsgSendSuperExit:

/********************************************************************
 * void objc_msgSend_stret(void *structAddr, id self, SEL _cmd, ...)
 ********************************************************************/
	ENTRY	_objc_msgSend_stret
	cmplwi	r4, 0
	beq	LMsgSendStretNil
	lwz	r12, CLS_ISA(r4)
	CacheLookup	r5, LMsgSendStretHit, LMsgSendStretMiss
LMsgSendStretHit:
	lwz	r12, METHOD_IMP(r12)
	mtctr	r12
	li	r11, 1				; struct return
	bctr
LMsgSendStretMiss:
	lwz	r12, CLS_ISA(r4)
	SlowLookup	r4, r5
	mtctr	r12
	li	r11, 1
	bctr
LMsgSendStretNil:
	// the struct is not touched
	blr
LMsgSendStretExit:

/********************************************************************
 * void objc_msgSendSuper_stret(void *structAddr, struct objc_super *super, SEL _cmd, ...)
 ********************************************************************/
	ENTRY	_objc_msgSendSuper_stret
	lwz	r12, 4(r4)
	CacheLookup	r5, LMsgSendSuperStretHit, LMsgSendSuperStretMiss
LMsgSendSuperStretHit:
	lwz	r12, METHOD_IMP(r12)
	lwz	r4, 0(r4)
	mtctr	r12
	li	r11, 1
	bctr
LMsgSendSuperStretMiss:
	lwz	r12, 4(r4)
	lwz	r4, 0(r4)
	SlowLookup	r4, r5
	mtctr	r12
	li	r11, 1
	bctr
LMsgSendSuperStretExit:

/********************************************************************
 * _objc_msgForward_impcache: the implementation cached for selectors the class does not implement.
 * Not a C function: r11 is nonzero for a struct return.
 ********************************************************************/
	STATIC_ENTRY	__objc_msgForward_impcache
	cmplwi	r11, 0
	bne	__objc_msgForward_stret
	b	__objc_msgForward

/********************************************************************
 * id _objc_msgForward(id self, SEL _cmd, ...)
 *
 * Calls the forward handler, or sends [self forward:sel :margs]. The marg_list is laid down on the stack:
 * the 13 floating point registers, the 6 word linkage area and the 8 register arguments, then the
 * stack arguments (the layout objc_msgSendv reads back). It is built right below the caller's frame.
 ********************************************************************/
	.data
	.align	2
	.private_extern	_FwdSel
_FwdSel:
	.long	0

	.cstring
	.align	2
LUnkSelStr:
	.ascii	"Does not recognize selector %s (while forwarding %s)\0"

	.text
	.align	2
// r12 = &word of the data that the label names (PIC)
	.macro	LoadForwardHandler
	mflr	r0
	bcl	20, 31, 1f
1:
	mflr	r12
	mtlr	r0
	addis	r12, r12, ha16($0-1b)
	lwz	r12, lo16($0-1b)(r12)		; the address of the handler variable
	lwz	r12, 0(r12)			; the handler
	.endmacro

	.non_lazy_symbol_pointer
LForwardHandlerPtr:
	.indirect_symbol __objc_forward_handler
	.long	0
LForwardStretHandlerPtr:
	.indirect_symbol __objc_forward_stret_handler
	.long	0
	.text

	ENTRY	__objc_msgForward
	LoadForwardHandler	LForwardHandlerPtr
	cmplwi	r12, 0
	mtctr	r12
	bnectr					; a handler is installed
	mr	r11, r3				; receiver
	mr	r12, r4				; selector
	b	LMsgForwardCommon

	ENTRY	__objc_msgForward_stret
	LoadForwardHandler	LForwardStretHandlerPtr
	cmplwi	r12, 0
	mtctr	r12
	bnectr
	mr	r11, r4
	mr	r12, r5

LMsgForwardCommon:
	// r11 = receiver, r12 = selector
	mflr	r0
	bcl	20, 31, 2f
2:
	mflr	r2
	mtlr	r0
	addis	r2, r2, ha16(_FwdSel-2b)
	lwz	r2, lo16(_FwdSel-2b)(r2)	; forward::
	cmplw	r2, r12
	beq	LMsgForwardError

	mflr	r0
	stw	r0, 8(r1)
	stw	r3, 24(r1)
	stw	r4, 28(r1)
	stw	r5, 32(r1)
	stw	r6, 36(r1)
	stw	r7, 40(r1)
	stw	r8, 44(r1)
	stw	r9, 48(r1)
	stw	r10, 52(r1)
	stfd	f1, -104(r1)
	stfd	f2, -96(r1)
	stfd	f3, -88(r1)
	stfd	f4, -80(r1)
	stfd	f5, -72(r1)
	stfd	f6, -64(r1)
	stfd	f7, -56(r1)
	stfd	f8, -48(r1)
	stfd	f9, -40(r1)
	stfd	f10, -32(r1)
	stfd	f11, -24(r1)
	stfd	f12, -16(r1)
	stfd	f13, -8(r1)

	mr	r3, r11				; receiver
	mr	r4, r2				; forward::
	mr	r5, r12				; the selector
	subi	r6, r1, 13*8			; &margs
	stwu	r1, -(56+13*8)(r1)
	bl	_objc_msgSend			; [self forward:sel :margs]
	addi	r1, r1, 56+13*8
	lwz	r0, 8(r1)
	mtlr	r0
	blr

LMsgForwardError:
	// __objc_error(receiver, "Does not recognize selector %s (while forwarding %s)", "forward::", selector)
	mr	r6, r12
	mr	r5, r2
	mr	r3, r11
	mflr	r0
	bcl	20, 31, 3f
3:
	mflr	r4
	mtlr	r0
	addis	r4, r4, ha16(LUnkSelStr-3b)
	addi	r4, r4, lo16(LUnkSelStr-3b)
	stwu	r1, -64(r1)
	bl	___objc_error			; never returns
	trap

/********************************************************************
 * id objc_msgSendv(id self, SEL op, unsigned arg_size, marg_list arg_frame)
 * The marg_list is the one _objc_msgForward lays down.
 ********************************************************************/
	ENTRY	_objc_msgSendv
	mflr	r0
	stw	r0, 8(r1)
	cmplwi	r5, 32
	ble+	LMsgSendvMinFrame
	mr	r12, r1
	sub	r11, r1, r5
	rlwinm	r1, r11, 0, 0, 27
	stwu	r12, -32(r1)
	b	LMsgSendvHaveFrame
LMsgSendvMinFrame:
	stwu	r1, -64(r1)
LMsgSendvHaveFrame:
	lfd	f1, 0(r6)
	lfd	f2, 8(r6)
	lfd	f3, 16(r6)
	lfd	f4, 24(r6)
	lfd	f5, 32(r6)
	lfd	f6, 40(r6)
	lfd	f7, 48(r6)
	lfd	f8, 56(r6)
	lfd	f9, 64(r6)
	lfd	f10, 72(r6)
	lfd	f11, 80(r6)
	lfd	f12, 88(r6)
	lfd	f13, 96(r6)
	subi	r0, r5, (2*4)-3
	srwi.	r0, r0, 2
	beq	LMsgSendvSendIt
	mtctr	r0
	lwz	r5, 32+(13*8)(r6)
	bdz	LMsgSendvSendIt
	addi	r11, r6, 36+(13*8)
	lwz	r6, 0(r11)
	bdz	LMsgSendvSendIt
	lwz	r7, 4(r11)
	bdz	LMsgSendvSendIt
	lwz	r8, 8(r11)
	bdz	LMsgSendvSendIt
	lwz	r9, 12(r11)
	bdz	LMsgSendvSendIt
	lwzu	r10, 16(r11)
	bdz	LMsgSendvSendIt
	addi	r12, r1, 24+32-4
LMsgSendvArgLoop:
	lwzu	r0, 4(r11)
	stwu	r0, 4(r12)
	bdnz	LMsgSendvArgLoop
LMsgSendvSendIt:
	bl	_objc_msgSend
	lwz	r1, 0(r1)
	lwz	r0, 8(r1)
	mtlr	r0
	blr

	ENTRY	_objc_msgSendv_fpret
	b	_objc_msgSendv

	// objc_msgSendv_stret is not ported: nothing in this tree calls it
	ENTRY	_objc_msgSendv_stret
	trap

/********************************************************************
 * void method_invoke(id receiver, Method m, ...)
 ********************************************************************/
	ENTRY	_method_invoke
	lwz	r12, METHOD_IMP(r4)
	lwz	r4, METHOD_NAME(r4)
	mtctr	r12
	bctr

	ENTRY	_method_invoke_stret
	lwz	r12, METHOD_IMP(r5)
	lwz	r5, METHOD_NAME(r5)
	mtctr	r12
	bctr

	.section __DATA,__objc_msg_break
	.long	0
	.long	0

#endif

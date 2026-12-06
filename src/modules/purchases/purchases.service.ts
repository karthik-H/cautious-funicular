import { prisma } from "../../lib/prisma.js";
import { conflict, notFound } from "../../lib/errors.js";

export async function purchase(userId: string, productId: string, quantity: number) {
  return prisma.$transaction(async (tx) => {
    // Conditional decrement: only succeeds if enough stock exists, which prevents
    // overselling even when several customers buy at the same moment.
    const updated = await tx.inventory.updateMany({
      where: { productId, quantity: { gte: quantity } },
      data: { quantity: { decrement: quantity } },
    });

    if (updated.count === 0) {
      const inventory = await tx.inventory.findUnique({ where: { productId } });
      if (!inventory) throw notFound("Product not found");
      throw conflict(
        "INSUFFICIENT_STOCK",
        `Only ${inventory.quantity} unit(s) available, requested ${quantity}`,
      );
    }

    await tx.stockMovement.create({
      data: { productId, userId, change: -quantity, type: "PURCHASE" },
    });

    return tx.purchase.create({
      data: { userId, productId, quantity },
      include: { product: { select: { name: true } } },
    });
  });
}

export function listPurchasesForUser(userId: string) {
  return prisma.purchase.findMany({
    where: { userId },
    include: { product: { select: { name: true } } },
    orderBy: { createdAt: "desc" },
  });
}

export function listAllPurchases() {
  return prisma.purchase.findMany({
    include: {
      product: { select: { name: true } },
      user: { select: { id: true, name: true, email: true } },
    },
    orderBy: { createdAt: "desc" },
  });
}

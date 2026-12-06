import { Router } from "express";
import { z } from "zod";
import { parse } from "../../middleware/validate.js";
import { login, register } from "./auth.service.js";

export const authRouter = Router();

const registerSchema = z.object({
  name: z.string().trim().min(1).max(100),
  email: z.email(),
  password: z.string().min(8).max(128),
});

const loginSchema = z.object({
  email: z.email(),
  password: z.string().min(1),
});

authRouter.post("/register", async (req, res) => {
  res.status(201).json(await register(parse(registerSchema, req.body)));
});

authRouter.post("/login", async (req, res) => {
  res.json(await login(parse(loginSchema, req.body)));
});

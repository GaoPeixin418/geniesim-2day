# Day 1 冒烟基线：fake_infer_server（全链路验证）

**日期**：2026-12-17 22:24–22:52（UTC+8）
**环境**：闪电算力 RTX 4090 24G / driver 580.119.02 / Ubuntu 22.04 / Docker（containerd 共享存储）/ geniesim4 镜像本地构建（Isaac Sim 6.2 + ROS 2 Jazzy + Python 3.12）
**任务**：`g2op_if_pick_block_color`（`table_task_1_g2_op`，本体 G2_omnipicker）
**策略**：`scripts/fake_infer_server.py`——回显当前关节角的假策略，机器人原地静止。**作用不是拿分，是验证「仿真 + websocket/msgpack 协议 + 评分器」全链路。**

## 结果

| 指标 | 值 | 解读 |
|---|---|---|
| 指令变体 | 10 个（左/右臂 × 红/黄/蓝/绿/紫 5 色） | `--benchmark.num_episode=1` 实际按指令变体展开 |
| 每变体 episode | 2 | statistics.scores 每个指令下 `[0.0, 0.0]` |
| 总分 | **0.0（预期）** | 假策略不输出有效动作，StepOut 叶节点 SCORE=0 |
| 评分树 | 完整生成 | ActionList → ActionSetWaitAny → Follow（未完成）/StepOut（完成） |
| 单 episode 墙钟 | ~1.1 min（物理 50+ Hz 后） | 全程 28.6 min / 20 episode |
| 协议 | websocket + msgpack，单帧观测 payload ~262KB | fake server 全程 150+ 次推理请求零错误 |

## 关键结论

1. **链路健康**：场景加载 → 物理步进（warmup 后 53.88 Hz）→ 每步推理调用 → 动作下发 → 评分树落盘，全部正常。
2. **评分器是结构化的**：评分树能精确定位「策略卡在哪一步」——本次 Follow 失败（没移动）、StepOut 完成（场景初始化成功）。明天接真策略后，这棵树就是诊断短板的核心工具。
3. **冷启动规律**：首次运行物理频率 0.02 Hz（PhysX cooking + shader 编译），120s 初始化超时；缓存持久化后第二次 53.88 Hz（见 PITFALLS P1-1）。
4. **产出文件**：`evaluate_ret_00.json`（522KB，评分树 + statistics + checkpoint 断点清单）、`checkpoint_manifest.json`（64KB，任务清单状态）。

## 下一步（Day 2）

- 接真基线策略 checkpoint（官方 π0 类权重），同任务重跑，拿到**非零成功率**
- `robust` 套件扰动消融 → `analyze_results.py` 出表出图
